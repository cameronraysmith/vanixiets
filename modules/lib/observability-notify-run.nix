# The failure notifier's posting and episode code, shared by systemd and
# launchd (ADR-009 item 11; S3 design D3, D4, D9; design D6).
#
# flake.lib.observabilityNotifyScripts pkgs { ntfySend; stampDir; hostName;
# topic ? "fleet-alerts"; logFile ? "<stampDir>/failed.log"; retrySec ? 60;
# retryDelaySec ? 10; repeatSec ? 82800; systemd ? null; } returns the `failed` and
# `resolved` scripts, and `failedRetry`, which observability-notify@.service runs on NixOS and which
# retries `failed` while its post is refused. With `systemd`, the host's
# package, the notice of a unit in flake.lib.observabilityNotifyLines has a
# second line, which `lastLine` reads from the journal, and a suppressed
# failure starts a timer that runs the script `recheck`. With the defaults the text of
# `failed` and `resolved`, and so their store paths, are what
# modules/nixos/observability-notify.nix rendered before they moved here. A
# function, so that checks.x86_64-linux.otel-collector-config can rehearse
# them against a temporary stamp directory and a recording ntfy-send.
#
# flake.lib.observabilityNotifyRun pkgs { label; host; topic ? "fleet-alerts";
# tokenFile; stateDir; logFile; minIntervalSec ? 900; } is the launchd
# counterpart of OnFailure plus the RESOLVED hooks, which launchd lacks:
# `observability-notify-run -- <command…>` runs the command, then `resolved
# start <label>` if it exited 0 and `failed <label>` otherwise, and exits with
# the command's code, so launchd records it. One episode per label: FAILED
# when a run fails after a pass or a first run fails, RESOLVED when a run
# passes after a posted FAILED. The FAILED of an episode that begins within
# minIntervalSec of the last one waits for the first run that fails after that
# time, and is not posted if a run passes before. launchd has no failed state
# to ask later, so a caller's job must run on a short schedule, as the two
# envelopes do every 300 s. A run that fails 23 h or more
# after the episode's last post posts STILL FAILING. ntfy-send reads the token through
# NTFY_TOKEN_FILE, set only for its calls; on darwin, as on NixOS, it posts
# with the store curl and verifies ntfy against caddy's root, at
# ntfy.sciexp.internal.
# checks.x86_64-linux.otel-collector-darwin runs it over a
# recording ntfy-send.
{ config, lib, ... }:
let
  observabilityNotifyScripts =
    pkgs:
    {
      ntfySend,
      stampDir,
      hostName,
      topic ? "fleet-alerts",
      logFile ? "${stampDir}/failed.log",
      retrySec ? 60,
      retryDelaySec ? 10,
      # 23 h rather than 24, because a nightly job does not end at the same
      # second each night.
      repeatSec ? 23 * 3600,
      systemd ? null,
    }:
    rec {
      # `lastLine <unit>`, run by OnFailure=, prints the last line the failed
      # run of the unit wrote itself, where the list lets it be sent, and
      # nothing otherwise. systemd names the run in MONITOR_INVOCATION_ID,
      # and its own lines about the unit do not match it.
      lastLine = pkgs.writeShellScript "observability-notify-last-line" ''
        export LC_ALL=C.UTF-8
        unit=''${1%.service}
        [ -n "''${MONITOR_INVOCATION_ID:-}" ] || exit 0
        allowed=
        ${lib.concatMapStringsSep "\n" (entry: ''
          pattern=${lib.escapeShellArg "^(${entry.units})$"}
          if [[ $unit =~ $pattern ]]; then allowed=${lib.escapeShellArg "^(${entry.line})$"}; fi
        '') config.flake.lib.observabilityNotifyLines}
        [ -n "$allowed" ] || exit 0
        # The run's last words may still be on their way to the journal.
        ${pkgs.coreutils}/bin/timeout 5 ${toString systemd}/bin/journalctl --sync || true
        line=$(${pkgs.coreutils}/bin/timeout 5 ${toString systemd}/bin/journalctl --quiet --no-pager --output=cat --lines=1 \
          "_SYSTEMD_INVOCATION_ID=$MONITOR_INVOCATION_ID") || exit 0
        line=''${line//[[:cntrl:]]/}
        if [[ $line =~ $allowed ]]; then
          printf '%s\n' "''${line:0:200}"
        fi
      '';

      # A failure episode posts FAILED once, and STILL FAILING at a failed run
      # repeatSec or more after its last post. The stamp holds the episode's
      # state, the time of its first failure and the number of its failed runs
      # that got here; a run ended by a shutdown does not, nor one whose post
      # was refused. A unit whose last post was less than
      # OBSERVABILITY_NOTIFY_MIN_INTERVAL_SEC ago opens a `suppressed` episode
      # instead, which the resolve hooks end without a post. If it goes on, the
      # first failure after that time posts the FAILED, or under systemd
      # `recheck`, if the unit has not failed again by then. Its timer has the
      # end of the interval in its name, so several failures start one timer,
      # and one that is late does not stand in for the next interval's. It
      # waits a second more, so that it finds the stamp written. A timer that
      # cannot be started fails this script. A persistent crash loop
      # therefore yields one FAILED/RESOLVED pair, then at most one new pair per
      # interval per unit; detecting crash loops by restart rate belongs to S3.
      # A failed post leaves the stamp as it was, so the next failure posts
      # again. Each posted FAILED and STILL FAILING appends
      # `<epoch> <unit> <host>` to failed.log; a suppressed episode and a failed
      # post append nothing.
      failed = pkgs.writeShellScript "observability-notify-failed" ''
        : "''${OBSERVABILITY_NOTIFY_MIN_INTERVAL_SEC:?}"
        unit="$1"
        stamp="${stampDir}/$unit"
        last="${stampDir}/last-failed/$unit"
        now=$(${pkgs.coreutils}/bin/date +%s)
        state=suppressed since=$now runs=1
        if [ -e "$stamp" ]; then
          read -r state since runs < "$stamp"
          # A stamp of an earlier version holds the state alone.
          since=''${since:-$(< "$last")}
          runs=''${runs:+$((runs + 1))}
        fi
        text="FAILED $unit on ${hostName}"
        wait=$OBSERVABILITY_NOTIFY_MIN_INTERVAL_SEC
        if [ "$state" = posted ]; then
          began=$(LC_ALL=C TZDIR=${pkgs.tzdata}/share/zoneinfo TZ=America/New_York \
            ${pkgs.coreutils}/bin/date -d "@$since" '+%b %-d, %-I:%M %p ET')
          text="STILL FAILING $unit on ${hostName}"$'\n'"since $began''${runs:+; $runs failed runs reported}"
          wait=${toString repeatSec}
        fi
        if [ -s "$last" ] && [ $((now - $(< "$last"))) -lt "$wait" ]; then
          ${
            lib.optionalString (systemd != null) ''
              if [ "$state" = suppressed ]; then
                due=$(($(< "$last") + wait))
                again="observability-notify-recheck-$due-''${unit%.service}"
                ${systemd}/bin/systemctl is-active --quiet "$again.timer" \
                  || ${systemd}/bin/systemd-run --quiet --unit="$again.service" \
                    --on-active=$((due - now + 1)) --timer-property=AccuracySec=1s ${recheck} "$unit" || exit 1
              fi
            ''
          }echo "$state $since $runs" > "$stamp"
          exit 0
        fi
        ${
          if systemd == null then
            ''${ntfySend} "$text" ${topic} || exit 1''
          else
            ''
              line=$(${lastLine} "$unit") || true
              ${ntfySend} "$text''${line:+$'\n'$line}" ${topic} || exit 1''
        }
        ${pkgs.coreutils}/bin/mkdir -p "${stampDir}/last-failed"
        echo "$now" > "$last"
        echo "posted $since $runs" > "$stamp"
        # R9.1 counts these lines (design D9). The evaluator, a DynamicUser,
        # reads the log, so it is created world-readable.
        log="${logFile}"
        [ -e "$log" ] || ${pkgs.coreutils}/bin/install -m 0644 /dev/null "$log"
        printf '%s %s %s\n' "$now" "$unit" "${hostName}" >> "$log"
      '';

      # Run by the timer of a suppressed failure once the interval is over:
      # starts the notifier again if the unit has failed and was not started
      # since. A unit that was stopped is not failed, nor is one after a
      # reboot, `systemctl reset-failed` or a switch, which runs that; then the
      # unit's next run decides. Nor is one that waits for its automatic
      # restart. The notifier counts each of its starts as a failed run, and
      # this one is none. If the unit fails by itself at the same moment,
      # systemd merges the two starts of the one notifier unit.
      recheck = pkgs.writeShellScript "observability-notify-recheck" ''
        unit="$1"
        stamp="${stampDir}/$unit"
        ${toString systemd}/bin/systemctl is-failed --quiet "$unit" && [ -e "$stamp" ] || exit 0
        read -r state since runs < "$stamp"
        [ "$state" = suppressed ] || exit 0
        echo "$state $since ''${runs:+$((runs - 1))}" > "$stamp"
        ${toString systemd}/bin/systemctl start --no-block "observability-notify@$unit.service"
      '';

      # Runs as root (`+`) after a notified unit starts (`start`) or stops
      # (`stop`); a failed post leaves the stamp for the next chance and never
      # fails the unit.
      resolved = pkgs.writeShellScript "observability-notify-resolved" ''
        mode="$1"
        unit="$2"
        stamp="${stampDir}/$unit"
        if [ -e "$stamp" ] && { [ "$mode" = start ] || [ "''${SERVICE_RESULT:-}" = success ]; }; then
          read -r state _ < "$stamp"
          if [ "$state" = suppressed ]; then
            ${pkgs.coreutils}/bin/rm -f "$stamp"
          else
            ${ntfySend} "RESOLVED $unit on ${hostName}" ${topic} && ${pkgs.coreutils}/bin/rm -f "$stamp"
          fi
        fi
        exit 0
      '';

      # `failed` until it succeeds, waiting retryDelaySec after each failure
      # while another attempt can start within retrySec of the first. A relay
      # that is unreachable or rate-limiting for under retrySec therefore
      # leaves no failed notifier unit, and one broken for longer still does.
      # Each attempt is bounded by ntfy-send's 5 s timeout, so a run ends
      # within retrySec + 5 s, inside systemd's default 90 s TimeoutStartSec.
      failedRetry = pkgs.writeShellScript "observability-notify-failed-retry" ''
        deadline=$((SECONDS + ${toString retrySec}))
        until ${failed} "$1"; do
          if [ $((SECONDS + ${toString retryDelaySec})) -gt "$deadline" ]; then
            exit 1
          fi
          ${pkgs.coreutils}/bin/sleep ${toString retryDelaySec}
        done
      '';
    };
in
{
  flake.lib = {
    inherit observabilityNotifyScripts;
    observabilityNotifyRun =
      pkgs:
      {
        label,
        host,
        topic ? "fleet-alerts",
        tokenFile,
        stateDir,
        logFile,
        minIntervalSec ? 900,
      }:
      let
        scripts = observabilityNotifyScripts pkgs {
          ntfySend = lib.getExe pkgs.ntfy-send;
          stampDir = stateDir;
          hostName = host;
          inherit topic logFile;
        };
        token = "NTFY_TOKEN_FILE=${lib.escapeShellArg tokenFile}";
      in
      pkgs.writeShellApplication {
        name = "observability-notify-run";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          [ "''${1:-}" = -- ] && shift
          export OBSERVABILITY_NOTIFY_MIN_INTERVAL_SEC=${toString minIntervalSec}
          mkdir -p "${stateDir}"
          rc=0
          "$@" || rc=$?
          if [ "$rc" = 0 ]; then
            env ${token} ${scripts.resolved} start ${lib.escapeShellArg label}
          else
            env ${token} ${scripts.failed} ${lib.escapeShellArg label} \
              || echo "observability-notify-run: posting FAILED ${label} on ${host} failed; the next failing run posts again" >&2
          fi
          exit "$rc"
        '';
      };
  };
}
