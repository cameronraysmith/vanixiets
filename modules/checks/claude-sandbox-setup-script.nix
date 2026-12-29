# Checks the sandbox setup step: the `claude-sandbox-setup` and `sandbox-setup`
# apps (modules/apps/sandbox-setup.nix and its .sh sidecars). It also checks
# the bootstrap a Claude Code cloud environment's setup box holds, and the
# Antigravity install step, scripts/sandbox-bootstrap.sh, which
# .agents/environment.json and the Makefile's `sandbox-bootstrap` target run.
#
# Evaluation-time obligations: the asserts fire when this attribute is
# evaluated, over each package's script text. The attribute's build depends on
# both packages, whose writeShellApplication builds shellcheck them. The build
# shellchecks the install script and runs it unmodified against stubs and
# fixtures, failing on any row whose status, log line or file differs. The dev
# shell warm-up's rows source its sidecar against a fixture clone and a stub
# nix. The session notice's rows source its sidecar against fixture logs and
# Claude Code settings files. The repository context's rows run the flake's own
# composer, or a stub, in a fixture clone.
#
# - the bootstrap is at most 200 columns per line, a tab counting 8, since the
#   platform refuses a wider setup-script line (A187);
# - the bootstrap that the app module's comment and the claude-sandbox
#   README document, and the install script's `nix run` command, equal the
#   lines generated here from lib/caches.nix, and the install script holds
#   the /etc/environment step generated here;
# - .agents/environment.json's only key is `install`, which runs the install
#   script and cannot fail, since a failed install may stop the conversation,
#   and the Makefile's target runs the same script;
# - each script realises with `--max-jobs 0 --option builders ''`, so a
#   profile's closure is never built;
# - its C, S and K are the two caches' entries in lib/caches.nix, S and K as
#   bash arrays expanded only quoted, since the Q97 probe saw an unquoted
#   string split into arguments;
# - it ends in `exit 0`, since a non-zero setup step stops the session from
#   starting;
# - no profile is named root, so a root-running platform selects one only by
#   name;
# - each profile in `flake.lib.sandboxSetupProfiles` names its home
#   configuration's user, home and bootstrap report directory.
{
  config,
  lib,
  self,
  ...
}:
let
  caches = self.lib.caches;
  hosts = [
    "cache.scientistexperience.net"
    "cache.nixos.org"
  ];
  pick =
    prefix: entries:
    let
      picked = lib.filter (e: lib.any (h: lib.hasPrefix (prefix h) e) hosts) entries;
    in
    assert lib.assertMsg (
      lib.length picked == lib.length hosts
    ) "lib/caches.nix must name exactly one entry per host in ${toString hosts}";
    picked;
  substituters = pick (h: "https://${h}") caches.substituters;
  publicKeys = pick (h: "${h}-") caches.publicKeys;
  fleetCache = lib.head (lib.filter (lib.hasPrefix "https://${lib.head hosts}") substituters);

  # One `nix run` command split with `\` continuations: the platform refuses a
  # setup-script line wider than 200 columns, a tab counting 8 (A187).
  nixRun = head: app: [
    "${head} \\"
    "  --option substituters ${lib.escapeShellArg (lib.concatStringsSep " " substituters)} \\"
    "  --option trusted-public-keys ${lib.escapeShellArg (lib.concatStringsSep " " publicKeys)} \\"
    "  --option accept-flake-config false \\"
    "  ${lib.escapeShellArg "git+https://github.com/cameronraysmith/vanixiets?ref=main&shallow=1#${app}"}"
  ];
  bootstrap = [ "#!/bin/bash" ] ++ nixRun "nix run" "claude-sandbox-setup" ++ [ "exit 0" ];
  columns = line: lib.stringLength line + 7 * (lib.length (lib.splitString "\t" line) - 1);
  wide = lib.filter (line: columns line > 200) bootstrap;
  documents = {
    "modules/apps/sandbox-setup.nix" = lib.concatMapStrings (l: "  #   ${l}\n") bootstrap;
    "modules/home/users/claude-sandbox/README.md" = lib.concatLines bootstrap;
  };
  undocumented = lib.filter (
    file: !lib.hasInfix documents.${file} (builtins.readFile (../.. + "/${file}"))
  ) (lib.attrNames documents);

  # Whether `expected` appears as consecutive lines of `text`, each compared
  # without its leading whitespace, so indentation is the formatter's.
  holdsLines =
    expected: text:
    let
      trim = map (line: lib.head (builtins.match "[[:space:]]*(.*)" line));
      want = trim expected;
      lines = trim (lib.splitString "\n" text);
      n = lib.length want;
    in
    lib.any (i: lib.sublist i n lines == want) (lib.range 0 (lib.length lines - n));
  installScript = ../../scripts/sandbox-bootstrap.sh;
  selectScript = ../apps/sandbox-setup-select.sh;
  warmScript = ../apps/sandbox-setup-warm.sh;
  noticeScript = ../apps/sandbox-setup-notice.sh;
  setupTail = ''

    [ -z "$N" ] || session_start_notice "$N" "$marker" "$(notice_kind "$H")" "$(notice_error "$L/run.log" "$b0")" "$L"
    warm_dev_shells "''${SANDBOX_CLONE:-}" "''${W[@]}"
    exit 0'';
  # The antigravity profile's PATH files, each placed under the fixture root $P.
  listed = lib.concatMapStringsSep " " (
    file: ''"$P${file}"''
  ) config.flake.lib.sandboxSetupProfiles.antigravity.platformPathFiles;
  installText = builtins.readFile installScript;
  # The pre-Nix installer the install script runs, by the path it names
  # relative to the repository root.
  installer = "scripts/bootstrap.sh";
  callsMake =
    builtins.match "(.*[^[:alnum:]_.-])?make([^[:alnum:]_.-].*)?" (
      builtins.replaceStrings [ "\n" ] [ " " ] installText
    ) != null;
  installRun = nixRun "nix --extra-experimental-features 'nix-command flakes' run" "sandbox-setup";
  defaultBin = "/nix/var/nix/profiles/default/bin";
  escapedBin = builtins.replaceStrings [ "/" ] [ "\\/" ] defaultBin;
  installPath = [
    ''if awk "/^PATH=[\"']?\/opt\/antigravity\/bin:/ && !/${escapedBin}/ { found = 1 } END { exit !found }" "$etc_environment" 2>/dev/null; then''
    "if ! sudo -n true 2>/dev/null; then"
    ''echo "sandbox-bootstrap: cannot write $etc_environment without sudo"''
    ''elif ! sudo -n sed -i --follow-symlinks -E "/${escapedBin}/!s|^(PATH=[\"']?/opt/antigravity/bin:)|\1${defaultBin}:|" "$etc_environment"; then''
  ];
  install = "bash scripts/sandbox-bootstrap.sh || true";
  environment = builtins.fromJSON (builtins.readFile ../../.agents/environment.json);
  makeTarget = lib.findFirst (lib.hasInfix "\nsandbox-bootstrap:") "" (
    lib.splitString "\n\n" (builtins.readFile ../../Makefile)
  );

  # The repository context step, in sandbox-setup only, between the activation
  # and the marker.
  contextStep = ''

    t3=$(date +%s)
    [ "$repository_context" = false ] || compose_repository_context "$ar" "''${SANDBOX_CLONE:-.}" ${toString repositoryBudget}
    marker='';

  sidecar = "modules/apps/sandbox-setup-finish.sh";
  assignments = [
    "C=${lib.escapeShellArg fleetCache}"
    "S=(${lib.escapeShellArgs substituters})"
    "K=(${lib.escapeShellArgs publicKeys})"
  ];
  quoted = [
    "\"\${S[*]}\""
    "\"\${K[*]}\""
    "\"\${O[@]}\""
  ];

  profiles = config.flake.lib.sandboxSetupProfiles;
  repositoryBudget = config.flake.lib.agentContext.repository.budget;
  mismatched = lib.filter (profile: profile != null) (
    lib.mapAttrsToList (
      profile: p:
      let
        hm = self.homeConfigurations."${profile}@x86_64-linux".config;
        actual = {
          user = hm.home.username;
          home = hm.home.homeDirectory;
          logDirectory = hm.vanixiets.sandbox.bootstrapReport.directory;
        };
        declared = lib.getAttrs (lib.attrNames actual) p;
      in
      if actual == declared then
        null
      else
        "${profile}: ${builtins.toJSON declared} != ${builtins.toJSON actual}"
    ) profiles
  );

  # The obligations one setup package's script text must meet.
  holds =
    name: script:
    let
      lines = lib.filter (line: line != "") (
        map (line: lib.head (builtins.match "[[:space:]]*(.*)" line)) (lib.splitString "\n" script)
      );
      text = builtins.replaceStrings [ "\n" ] [ " " ] script;
      unquoted = builtins.replaceStrings quoted (map (_: "") quoted) text;
      missing = lib.filter (a: !lib.elem a lines) assignments;
    in
    assert lib.assertMsg (lib.hasInfix "--max-jobs 0 --option builders ''" text)
      "${name} must realise with `--max-jobs 0 --option builders ''`, never building a profile's closure";
    assert lib.assertMsg (
      missing == [ ]
    ) "${name} must set, from lib/caches.nix: ${lib.concatStringsSep " | " missing}";
    assert lib.assertMsg
      (
        lib.all (v: lib.length (lib.filter (lib.hasPrefix "${v}=") lines) == 1) [
          "C"
          "S"
          "K"
          "O"
        ]
        && lib.hasPrefix "O=(" (lib.findFirst (lib.hasPrefix "O=") "" lines)
        && lib.all (q: lib.hasInfix q text) quoted
      )
      "${name} must set C, S, K and O once each, O as a bash array, and expand them as ${lib.concatStringsSep ", " quoted}";
    assert lib.assertMsg (
      builtins.match ".*\\$\\{?[SKO]([^A-Za-z0-9_].*)?" unquoted == null
    ) "${name} expands S, K or O other than as ${lib.concatStringsSep ", " quoted}";
    assert lib.assertMsg (
      lib.last lines == "exit 0"
    ) "${sidecar} must end in `exit 0`, not `${lib.last lines}`";
    true;
in
{
  perSystem =
    {
      pkgs,
      system,
      config,
      ...
    }:
    let
      packages = {
        inherit (config.packages) claude-sandbox-setup sandbox-setup;
      };
      # The warm-up sidecar with each [from to] pair replaced, every `from`
      # still required to occur in the source.
      warmSource = builtins.readFile warmScript;
      warmMutant =
        name: pairs:
        let
          missing = lib.filter (pair: !lib.hasInfix (lib.head pair) warmSource) pairs;
        in
        assert lib.assertMsg (missing == [ ])
          "the warm-up mutant ${name} no longer applies to modules/apps/sandbox-setup-warm.sh: ${toString (map lib.head missing)}";
        pkgs.writeText "sandbox-setup-warm-${name}.sh" (
          builtins.replaceStrings (map lib.head pairs) (map lib.last pairs) warmSource
        );
      foreground = [
        ''setsid -f "$BASH"''
        ''"$BASH"''
      ];
      foregroundMutant = warmMutant "foreground" [ foreground ];
      dropReturn = [
        "2>&1\n  return 0\n}"
        "2>&1\n}"
      ];
      propagatingMutant = warmMutant "propagating" [
        foreground
        [
          ''archive=$rc/$(($(date +%s) - t))s" >>"$log"''
          ''archive=$rc/$(($(date +%s) - t))s" >>"$log"; return "$rc"''
        ]
        dropReturn
      ];
      launchMutant = warmMutant "launch-propagating" [ dropReturn ];
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        claude-sandbox-setup-script.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") {
        claude-sandbox-setup-script =
          assert lib.assertMsg (wide == [ ])
            "the setup box's bootstrap has lines over 200 columns (a tab counts 8), which the platform refuses (A187): ${lib.concatStringsSep " | " wide}";
          assert lib.assertMsg (undocumented == [ ])
            "the `nix run` command generated from lib/caches.nix is not written verbatim in: ${lib.concatStringsSep ", " undocumented}; expected:\n${
              lib.concatStringsSep "\n" (lib.mapAttrsToList (file: d: "${file}:\n${d}") documents)
            }";
          assert lib.assertMsg (mismatched == [ ])
            "flake.lib.sandboxSetupProfiles disagrees with the home configurations' user, home or bootstrap report directory: ${lib.concatStringsSep "; " mismatched}";
          assert lib.all lib.id (lib.mapAttrsToList (name: package: holds name package.text) packages);
          assert lib.assertMsg (holdsLines installRun installText && holdsLines installPath installText)
            "scripts/sandbox-bootstrap.sh must hold the /etc/environment step and the `nix run` command generated from lib/caches.nix:\n${lib.concatLines installPath}${lib.concatLines installRun}";
          assert lib.assertMsg (lib.hasInfix "\n\t@bash scripts/sandbox-bootstrap.sh" makeTarget)
            "the Makefile's sandbox-bootstrap target must run `bash scripts/sandbox-bootstrap.sh`";
          assert lib.assertMsg
            (
              lib.hasInfix ''"$BASH" "$root/${installer}" --yes --trusted-users || return'' installText
              && builtins.pathExists (../.. + "/${installer}")
            )
            "scripts/sandbox-bootstrap.sh must install Nix with `\"$BASH\" \"$root/${installer}\" --yes --trusted-users || return`, and ${installer} must exist";
          assert lib.assertMsg (
            !callsMake
          ) "scripts/sandbox-bootstrap.sh must not mention make: it runs on images without it";
          assert lib.assertMsg (
            environment == { inherit install; }
          ) ".agents/environment.json must be exactly ${builtins.toJSON { inherit install; }}";
          assert lib.assertMsg (
            !(profiles ? root)
          ) "no profile may be named root, since sandbox-setup falls back to the invoking user's name";
          assert lib.assertMsg (lib.all lib.id (
            lib.mapAttrsToList (
              profile: p:
              p.platformPathFiles == [ ]
              || lib.hasInfix "put_profiles_on_paths ${lib.escapeShellArgs p.platformPathFiles}\n" packages.sandbox-setup.text
            ) profiles
          )) "sandbox-setup must rewrite every file a profile's platformPathFiles lists";
          assert lib.assertMsg
            (lib.all (package: lib.hasInfix setupTail package.text) (lib.attrValues packages))
            "each setup app must write or remove the session notice after its marker, then start the dev shell warm-up just before `exit 0`:${setupTail}";
          assert lib.assertMsg
            (
              lib.hasInfix contextStep packages.sandbox-setup.text
              && !lib.hasInfix "repository_context" packages.claude-sandbox-setup.text
            )
            "sandbox-setup alone must compose the repository's context, after the activation and before its marker:${contextStep}";
          pkgs.runCommand "claude-sandbox-setup-script" { nativeBuildInputs = [ pkgs.shellcheck ]; } ''
            ${lib.concatMapStrings (package: "test -x ${lib.getExe package}\n") (lib.attrValues packages)}
            shellcheck ${installScript}

            # The unmodified install script, copied into a fixture tree whose
            # ${installer} is a stub, so the script finds the stub from its
            # own location; nix is absent and the daemon profile script does
            # not exist. Each row's PATH holds only the tools and stubs it
            # names.
            bash=${pkgs.bash}/bin/bash
            B=$PWD/base S=$PWD/stubs T=$PWD/tree
            mkdir -p "$B" "$S"/nix3 "$S"/nix0 "$S"/late "$S"/sudo-ok "$S"/sudo-fail "$S"/nix-none "$S"/nix-ok "$S"/nix-fails "$T"/scripts/bootstrap "$T"/modules/apps
            cp ${installScript} "$T"/scripts/sandbox-bootstrap.sh
            cp ${noticeScript} "$T"/modules/apps/sandbox-setup-notice.sh
            ln -s ${pkgs.coreutils}/bin/dirname ${pkgs.coreutils}/bin/mkdir ${pkgs.coreutils}/bin/tee ${pkgs.coreutils}/bin/tail ${pkgs.coreutils}/bin/wc ${pkgs.coreutils}/bin/rm ${pkgs.gawk}/bin/awk ${pkgs.gnused}/bin/sed "$B"/
            stub() { printf '#!%s\n%s\n' "$bash" "$2" >"$1"; chmod +x "$1"; }
            stub "$S"/nix3/nix 'echo stub nix; exit 3'
            stub "$S"/nix0/nix 'echo stub nix clone=''${SANDBOX_CLONE:-}; exit 0'
            failed='2026-12-10T00:00:00Z mode=none tip=abc rev=none dist=none skip=abc:eval/1 select=1s realise=skipped/0s activate=skipped/0s nix=2.35.6 P=none'
            ok='2026-12-10T00:00:00Z mode=tracked tip=abc rev=abc dist=0 skip= select=1s realise=0/1s activate=0/1s nix=2.35.6 P=/nix/store/x'
            # A setup app's marker and run.log line, written where the antigravity profile's are.
            stub "$S"/nix-none/nix "d=\$HOME/.local/state/sandbox-bootstrap; printf '\\033[31;1merror:\\033[0m GitHub access is not enabled for this session\\n' >>\"\$d\"/run.log; echo '$failed' >>\"\$d\"/setup.log"
            stub "$S"/nix-ok/nix "echo '$ok' >>\"\$HOME\"/.local/state/sandbox-bootstrap/setup.log"
            stub "$S"/nix-fails/nix 'echo "error: cannot fetch the setup app"; exit 3'
            stub "$S"/sudo-ok/sudo '[ "$1" = -n ] && shift; exec "$@"'
            ln -s ${pkgs.coreutils}/bin/true "$S"/sudo-ok/
            stub "$S"/sudo-fail/sudo 'exit 1'
            installer() { stub "$T"/${installer} "echo stub installer; ${pkgs.coreutils}/bin/cp $S/nix0/nix $S/late/nix; exit $1"; }
            fail() { echo "$1"; cat "$2"; exit 1; }
            # ANTIGRAVITY_BIN is $mark, a directory only in the notice rows.
            mark=$PWD/mark
            row() {
              local status=0
              rm -rf home "$S"/late/nix && mkdir home
              env -i HOME="$PWD/home" PATH="$4" ETC_ENVIRONMENT="$3" ANTIGRAVITY_BIN="$mark" "$bash" "$T"/scripts/sandbox-bootstrap.sh >"$1.out" 2>&1 || status=$?
              [ "$status" = "$2" ] || fail "$1: status $status, expected $2" "$1.out"
              echo "$1: status $status"
            }
            has() { grep -qF -- "$2" "$1" || fail "$1 lacks: $2" "$1"; }
            same() { cmp -s "$1" "$2" || fail "$1 differs from the expected:" "$1"; }

            row nix-exit-3 3 "$PWD/none" "$B:$S/nix3"
            has home/.local/state/sandbox-bootstrap/install.log 'stub nix'
            [ ! -e "$T"/GEMINI.md ] || fail 'nix-exit-3: a notice was written off Antigravity' "$T"/GEMINI.md
            row nix-exit-0 0 "$PWD/none" "$B:$S/nix0"
            has nix-exit-0.out "stub nix clone=$T"
            installer 7
            row installer-exit-7 7 "$PWD/none" "$B:$S/late"
            has home/.local/state/sandbox-bootstrap/install.log 'stub installer'
            [ -x "$S"/late/nix ] || fail 'installer-exit-7: the stub installer did not put nix on PATH' installer-exit-7.out
            ! grep -q 'stub nix' installer-exit-7.out || fail 'installer-exit-7: nix ran after the failed install' installer-exit-7.out
            installer 0
            row installer-then-nix 0 "$PWD/none" "$B:$S/late"
            has installer-then-nix.out 'stub installer'
            has installer-then-nix.out 'stub nix'

            printf 'LANG=C.UTF-8\nPATH=/opt/antigravity/bin:/usr/bin\n' >bare
            printf 'LANG=C.UTF-8\nPATH=/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin\n' >bare.want
            printf 'PATH="/opt/antigravity/bin:/usr/bin"\n' >double
            printf 'PATH="/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin"\n' >double.want
            printf "PATH='/opt/antigravity/bin:/usr/bin'\n" >single
            printf "PATH='/opt/antigravity/bin:/nix/var/nix/profiles/default/bin:/usr/bin'\n" >single.want
            for f in bare double single; do
              row "$f" 0 "$PWD/$f" "$B:$S/nix0:$S/sudo-ok"
              same "$f" "$f.want"
              row "$f-again" 0 "$PWD/$f" "$B:$S/nix0:$S/sudo-ok"
              same "$f" "$f.want"
            done
            cp bare.want link.want
            printf 'LANG=C.UTF-8\nPATH=/opt/antigravity/bin:/usr/bin\n' >link.target
            ln -s "$PWD/link.target" link
            row symlink 0 "$PWD/link" "$B:$S/nix0:$S/sudo-ok"
            [ -L link ] || fail 'symlink: no longer a symlink' symlink.out
            same link.target link.want
            printf 'PATH=/opt/antigravity/bin:/usr/bin\n' >nosudo
            cp nosudo nosudo.want
            row sudo-fails 0 "$PWD/nosudo" "$B:$S/nix0:$S/sudo-fail"
            has sudo-fails.out "sandbox-bootstrap: cannot write $PWD/nosudo without sudo"
            has sudo-fails.out 'stub nix'
            same nosudo nosudo.want

            # On Antigravity, the clone's GEMINI.md: written with its kind and
            # the run's first error line quoted when setup activates nothing or
            # never runs, and removed when setup activates a profile.
            mkdir "$mark"
            row notice-none 0 "$PWD/none" "$B:$S/nix-none"
            read -r first <"$T"/GEMINI.md
            [ "$first" = '<!-- vanixiets sandbox setup notice -->' ] || fail 'notice-none: no sentinel line' "$T"/GEMINI.md
            has "$T"/GEMINI.md 'Sandbox setup activated no vanixiets profile; this session has none'
            has "$T"/GEMINI.md "Setup's marker: $failed"
            has "$T"/GEMINI.md '    error: GitHub access is not enabled for this session'
            row notice-never-ran 3 "$PWD/none" "$B:$S/nix-fails"
            has "$T"/GEMINI.md "Setup's marker: none, so the setup app never ran"
            has "$T"/GEMINI.md '    error: cannot fetch the setup app'
            row notice-ok 0 "$PWD/none" "$B:$S/nix-ok"
            [ ! -e "$T"/GEMINI.md ] || fail 'notice-ok: the notice outlived a successful setup' "$T"/GEMINI.md

            # Claude Code's notice: session_start_notice sourced from its
            # sidecar, with a fixture log directory, home and settings file.
            C=$PWD/claude
            mkdir -p "$C"/log "$C"/home/.claude
            settings=$C/home/.claude/settings.json
            hook="cat $(printf %q "$C/log/notice.json") 2>/dev/null; exit 0"
            jq=${pkgs.jq}/bin/jq
            notice() {
              (PATH=${pkgs.coreutils}/bin:${pkgs.gawk}/bin:${pkgs.jq}/bin
                . ${noticeScript}
                session_start_notice "$settings" "$1" "$(notice_kind "$C/home")" "$(notice_error "$C/log/run.log" "$2")" "$C/log") >"$C/out" 2>&1 ||
                fail "$row: session_start_notice returned non-zero" "$C/out"
            }
            hooks() { "$jq" --arg c "$hook" '[.hooks.SessionStart[].hooks[] | select(.command == $c)] | length' "$settings"; }

            row=notice-claude-none
            printf 'error: an earlier run\n' >"$C"/log/run.log
            from=$(wc -c <"$C"/log/run.log)
            printf 'fetching\n\033[31;1merror:\033[0m GitHub `access` is not enabled for this session\nerror: a later line\n' >>"$C"/log/run.log
            notice "$failed" "$from"
            notice "$failed" "$from"
            "$jq" -r .hookSpecificOutput.additionalContext "$C"/log/notice.json >"$C"/context
            has "$C"/context 'Sandbox setup activated no vanixiets profile; this session has none'
            has "$C"/context "Setup's marker: $failed"
            has "$C"/context "    error: GitHub 'access' is not enabled for this session"
            ! grep -q -e 'an earlier run' -e 'a later line' "$C"/context || fail "$row: a line other than the run's first error" "$C"/context
            [ "$(hooks)" = 1 ] || fail "$row: not one notice hook" "$settings"
            "$bash" -c "$hook" | cmp -s - "$C"/log/notice.json || fail "$row: the hook does not print the notice" "$settings"
            echo "$row: the marker and the run's first error line quoted, one hook printing them"

            row=notice-claude-cleared
            notice "$ok" 0
            [ ! -e "$C"/log/notice.json ] && [ ! -e "$settings" ] || fail "$row: the notice or the settings file it made remains" "$C/out"
            echo "$row: the notice and the settings file only it made removed"

            row=notice-claude-older
            mkdir -p "$C"/home/.local/state/home-manager/gcroots
            ln -s "$C" "$C"/home/.local/state/home-manager/gcroots/current-home
            "$jq" -n '{model: "opus", hooks: {SessionStart: [{hooks: [{type: "command", command: "profile-hook"}]}]}}' >"$settings"
            cp "$settings" "$C"/settings.orig
            notice "''${failed/activate=skipped/activate=3}" 0
            "$jq" -r .systemMessage "$C"/log/notice.json >"$C"/message
            has "$C"/message 'Sandbox setup activated no new vanixiets profile; an older profile is still active'
            "$jq" -e '.model == "opus" and any(.hooks.SessionStart[].hooks[]; .command == "profile-hook")' "$settings" >/dev/null ||
              fail "$row: the settings file lost its own entries" "$settings"
            [ "$(hooks)" = 1 ] || fail "$row: not one notice hook" "$settings"
            echo "$row: an older profile named, the notice hook beside the settings file's own"

            row=notice-claude-restored
            notice "$ok" 0
            [ ! -e "$C"/log/notice.json ] || fail "$row: the notice remains" "$C/out"
            same "$settings" "$C"/settings.orig
            echo "$row: the settings file as it was before the failure"

            row=notice-claude-untouched
            printf '{"model":"opus"}\n' >"$settings"
            cp "$settings" "$C"/settings.orig
            notice "''${ok/activate=0/activate=current}" 0
            same "$settings" "$C"/settings.orig
            echo "$row: a settings file without the hook left byte for byte"

            # sandbox-setup's PATH rewrite, sourced from its sidecar and run
            # on fixture copies, under $P, of the files the antigravity
            # profile lists.
            P=$PWD/path
            E=$P/etc/environment D=$P/etc/antigravity-devbox/environment
            mkdir -p "$P"/etc/antigravity-devbox
            put() { (H=/home/antigravity; . ${selectScript}; put_profiles_on_paths "$@") >"$P/out" 2>&1; }
            nixdirs=/home/antigravity/.nix-profile/bin:/nix/var/nix/profiles/default/bin
            ubuntu='PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin"'
            platform=PATH=/opt/antigravity/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
            printf '%s\nLANG=C.UTF-8\n%s\n' "$ubuntu" "$platform" >"$E"
            printf '%s\nLANG=C.UTF-8\n%s\n' "$ubuntu" "PATH=/opt/antigravity/bin:$nixdirs:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" >"$E.want"
            printf '%s\n' "$platform" >"$D"
            cp "$D" "$P/devbox.orig"
            printf '%s\n' "PATH=/opt/antigravity/bin:$nixdirs:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" >"$P/devbox.want"
            put ${listed} || fail 'path: the rewrite of the listed files failed' "$P/out"
            same "$E" "$E.want"
            same "$D" "$P/devbox.want"
            put ${listed} || fail 'path-again: the second rewrite failed' "$P/out"
            same "$E" "$E.want"
            same "$D" "$P/devbox.want"
            has "$P/out" "PATH in $D already names the Nix profiles in place"
            echo 'path: both files rewritten once'
            printf 'LANG=C.UTF-8\n' >"$P/shapeless"
            cp "$P/shapeless" "$P/shapeless.want"
            cp "$P/devbox.orig" "$P/after-shapeless"
            ! put "$P/shapeless" "$P/after-shapeless" || fail 'path-shapeless: a file without a PATH= line was not reported as a failure' "$P/out"
            has "$P/out" "sandbox-setup: $P/shapeless has no PATH= line, a shape not recognised; unchanged"
            same "$P/shapeless" "$P/shapeless.want"
            same "$P/after-shapeless" "$P/devbox.want"
            echo 'path-shapeless: reported, left alone, the next file still rewritten'
            put "$P/absent" || fail 'path-absent: a missing file failed the rewrite' "$P/out"
            has "$P/out" "sandbox-setup: no $P/absent; skipped"
            [ ! -e "$P/absent" ] || fail 'path-absent: the rewrite created the file' "$P/out"
            echo 'path-absent: skipped, not created'

            # A terminal's login shell: the platform's profile.d rule, quoted
            # from /etc/profile.d/antigravity-devbox.sh, takes PATH from the
            # second file only when /opt/antigravity/bin is not yet on it. The
            # sandbox has no /opt or /nix, so the PATH the shell ends with is
            # resolved after mapping those three directories into fixtures.
            F=$PWD/terminal
            mkdir -p "$F"/opt/antigravity/bin "$F"/home/.nix-profile/bin "$F"/default/bin
            stub "$F"/opt/antigravity/bin/gh 'echo platform gh'
            stub "$F"/home/.nix-profile/bin/gh 'echo profile gh'
            stub "$F"/home/.nix-profile/bin/just 'echo just'
            stub "$F"/home/.nix-profile/bin/sd 'echo sd'
            stub "$F"/default/bin/nix 'echo nix'
            cat >"$F"/profile.sh <<'EOF'
            apply_path() {
              case ":''${PATH:-}:" in *:/opt/antigravity/bin:*) return ;; esac
              export PATH="$1"
            }
            while IFS= read -r line || [ -n "$line" ]; do
              case $line in
                PATH=*) apply_path "''${line#PATH=}" ;;
                [A-Za-z_]*=*) key=''${line%%=*}; [ -n "''${!key+set}" ] || export "$line" ;;
              esac
            done <"$ENVIRONMENT_FILE"
            EOF
            terminal() {
              local login mapped
              login=$(env -i HOME=/home/antigravity USER=antigravity ENVIRONMENT_FILE="$1" \
                PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin \
                "$bash" --noprofile --norc -c ". $F/profile.sh; printf %s \"\$PATH\"")
              mapped=$(printf %s "$login" | sed -e "s|/opt/antigravity/bin|$F/opt/antigravity/bin|" \
                -e "s|/home/antigravity/.nix-profile/bin|$F/home/.nix-profile/bin|" \
                -e "s|/nix/var/nix/profiles/default/bin|$F/default/bin|")
              found() { (PATH=$mapped && command -v "$1"); }
              [ "$(found nix)" = "$F/default/bin/nix" ] &&
                [ "$(found just)" = "$F/home/.nix-profile/bin/just" ] &&
                [ "$(found sd)" = "$F/home/.nix-profile/bin/sd" ] &&
                [ "$(found gh)" = "$F/opt/antigravity/bin/gh" ]
            }
            terminal "$D" || fail 'terminal: the rewritten file does not put the profile on PATH behind the platform' "$D"
            echo 'terminal: nix, just and sd from the profiles, gh from the platform'
            ! terminal "$P/devbox.orig" || fail 'terminal-unrewritten: the assertion passed without the rewrite' "$P/devbox.orig"
            echo 'terminal-unrewritten: fails as expected'

            # The repository's context: compose_repository_context sourced
            # from sandbox-setup-select.sh. The fixture clone is under the
            # repository's .gitignore, and the fixture home has a profile that
            # holds the flake's composer or a stub. A timeout stub records
            # its limits and allows 20 s, or 1 s while $X/hangs exists.
            # While $foreign is set, git takes the clone for another account's.
            X=$PWD/context
            composer=${config.packages.apm-context-compile}
            mkdir -p "$X"/home/.claude "$X"/bin "$X"/state "$X"/stub/bin "$X"/fragment "$X"/outside
            touch "$X"/home/.claude/CLAUDE.md
            printf -- '---\ndescription: fixture\napplyTo: "**"\n---\n\n## Fixture fragment\n' >"$X"/fragment/10-fixture.instructions.md
            stub "$X"/bin/timeout "echo \"\$1 \$2 \$3\" >>$X/limits; shift 3; limit=20; [ ! -e $X/hangs ] || limit=1; exec ${pkgs.coreutils}/bin/timeout \$limit \"\$@\""
            git=${pkgs.git}/bin/git foreign=
            # Runs the step after an activation whose result is $2, in a fresh
            # clone whose apm.yml is named $3, with the profile $4, in
            # directory $5 (default: one inside the clone).
            context() {
              row=$1
              rm -rf "$X"/clone "$X"/state "$X"/limits "$X"/home/.nix-profile
              mkdir -p "$X"/clone/modules/home/ai/plugins/agent-context-vanixiets/.apm "$X"/clone/modules/lib "$X"/clone/sub "$X"/state
              touch "$X"/clone/modules/lib/_fleet-source.nix
              cp -r "$X"/fragment "$X"/clone/modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions
              cp ${../../.gitignore} "$X"/clone/.gitignore
              printf 'name: %s\nversion: 0.0.0\nmarketplace:\n  packages:\n    - name: fixture\ncompilation:\n  source_attribution: true\n' "$3" >"$X"/clone/apm.yml
              "$git" -C "$X"/clone init -q
              "$git" -C "$X"/clone add -A
              "$git" -C "$X"/clone -c user.name=t -c user.email=t@t commit -q -m t
              (cd "$X"/clone && find .git -type f ! -name index -exec cksum {} + | sort) >"$X"/git.before
              ln -s "$4" "$X"/home/.nix-profile
              (H=$X/home U=t L=$X/state PATH=$X/bin:${
                lib.makeBinPath [
                  pkgs.coreutils
                  pkgs.gawk
                  pkgs.git
                ]
              }
                . ${selectScript}
                [ -z "$foreign" ] || export GIT_TEST_ASSUME_DIFFERENT_OWNER=1
                compose_repository_context "$2" "''${5:-$X/clone/sub}" ${toString repositoryBudget}) >"$X/out" 2>&1 || fail "$row: the step returned non-zero" "$X/out"
              [ -z "$("$git" -C "$X"/clone status --porcelain)" ] || fail "$row: git sees a change in the clone" "$X"/state/run.log
              (cd "$X"/clone && find .git -type f ! -name index -exec cksum {} + | sort) >"$X"/git.after
              same "$X"/git.after "$X"/git.before
            }
            written() { "$git" -C "$X"/clone status --porcelain --ignored --untracked-files=all | sort; }
            logged() {
              [ "$(wc -l <"$X"/state/setup.log)" = 1 ] &&
                grep -qE "^[0-9TZ:-]+ repository-context=$1/[0-9]+s agents-md=$2/${toString repositoryBudget} clone=$X/clone$" "$X"/state/setup.log ||
                fail "$row: unexpected line in setup.log" "$X"/state/setup.log
            }
            skipped() {
              [ "$(ls -A "$X"/state)" = setup.log ] && [ -z "$(written)" ] || fail "$row: the step ran" "$X/out"
              [ "$(cut -d' ' -f2- "$X"/state/setup.log)" = "repository-context=skipped reason=$1" ] || fail "$row: unexpected line in setup.log" "$X"/state/setup.log
              echo "$row: nothing composed, and setup.log says why"
            }

            context context-composed 0 vanixiets "$composer"
            [ -e "$X"/clone/AGENTS.md ] || fail "$row: no AGENTS.md" "$X"/state/run.log
            logged 0 "$(wc -c <"$X"/clone/AGENTS.md)"
            has "$X"/clone/AGENTS.md '## Fixture fragment'
            written >"$X"/written
            printf '!! %s\n' .agents/.context-compile-key .agents/.context-inputs-sha256 AGENTS.md CLAUDE.md >"$X"/written.want
            same "$X"/written "$X"/written.want
            has "$X"/limits '-k 5 30'
            # The key the dev shell's hook compares: its composer and the tier.
            echo "${lib.getExe config.packages.apm-context-compile} default" >"$X"/key.want
            same "$X"/clone/.agents/.context-compile-key "$X"/key.want
            (cd "$X"/clone && stat -c %u . AGENTS.md CLAUDE.md .agents/.context-compile-key .agents/.context-inputs-sha256 | sort -u) >"$X"/owners
            [ "$(cat "$X"/owners)" = "$(id -u)" ] || fail "$row: the files and the clone do not all belong to the account that ran the step" "$X"/owners
            echo "$row: the four ignored files written, owned like the clone by the account that ran the step (uid $(id -u)), under the key the dev shell's hook compares"

            stub "$X"/stub/bin/apm-context-compile 'exit 3'
            context context-failing current vanixiets "$X"/stub
            logged 3 none
            echo "$row: setup went on, the composer's failure only in its line"

            stub "$X"/stub/bin/apm-context-compile 'exec ${pkgs.coreutils}/bin/sleep 31'
            touch "$X"/hangs
            context context-hanging 0 vanixiets "$X"/stub
            rm "$X"/hangs
            logged 124 none
            has "$X"/limits '-k 5 30'
            echo "$row: stopped at the limit, the timeout only in its line"

            context context-not-activated 1 vanixiets "$X"/stub
            skipped 'no successful activation (activate=1)'
            context context-other-repository 0 other "$X"/stub
            skipped "another repository at $X/clone (apm.yml name: other)"
            context context-no-checkout 0 vanixiets "$X"/stub "$X"/outside
            skipped "no checkout git accepts at $X/outside (fatal: not a git repository (or any of the parent directories): .git)"
            foreign=1
            context context-other-owner 0 vanixiets "$X"/stub
            foreign=
            skipped "no checkout git accepts at $X/clone/sub (fatal: detected dubious ownership in repository at '$X/clone')"

            # The dev shell warm-up: warm_dev_shells sourced from $script, the
            # sidecar or a mutant of it, with a fixture clone and a fixture
            # home whose profile holds a stub nix. util-linux's setsid is
            # behind a stub that counts starts and refuses while
            # $W/setsid-fails exists, and a timeout stub records its limits
            # and allows 2 s. The stub nix records its session, stdin,
            # directory and arguments. Its develop waits for $W/go for at most
            # 5 s, then exits with $W/develop-rc, and its archive exits with
            # $W/archive-rc. Each row starts from an empty state directory.
            W=$PWD/warm
            mkdir -p "$W"/home/.nix-profile/bin "$W"/bin "$W"/clone
            ${pkgs.git}/bin/git -C "$W"/clone init -q
            ${pkgs.git}/bin/git -C "$W"/clone -c user.name=t -c user.email=t@t commit -q --allow-empty -m t
            head=$(${pkgs.git}/bin/git -C "$W"/clone rev-parse --short=12 HEAD)
            stub "$W"/bin/setsid "echo started >>$W/starts; [ ! -e $W/setsid-fails ] || { echo setsid refused >&2; exit 1; }; exec ${pkgs.util-linuxMinimal}/bin/setsid \"\$@\""
            stub "$W"/bin/timeout "echo \"\$1 \$2 \$3\" >>$W/limits; shift 3; exec ${pkgs.coreutils}/bin/timeout 2 \"\$@\""
            cat >"$W"/home/.nix-profile/bin/nix <<EOF
            #!$bash
            [ "\$*" = --version ] && { echo 'nix (Nix) 2.35.4'; exit 0; }
            echo "\$(awk '{print \$6}' /proc/\$\$/stat) \$(readlink /proc/\$\$/fd/0) \$PWD \$*" >>$W/calls
            case "\$*" in
              *' develop '*) for i in \$(seq 50); do [ -e $W/go ] && exit "\$(cat $W/develop-rc)"; sleep 0.1; done; exit 9 ;;
              *) exit "\$(cat $W/archive-rc)" ;;
            esac
            EOF
            chmod +x "$W"/home/.nix-profile/bin/nix
            reset() {
              rm -rf "$W"/state "$W"/starts "$W"/calls "$W"/limits "$W"/go "$W"/setsid-fails
              mkdir "$W"/state
              echo "$1" >"$W"/develop-rc
              echo "$2" >"$W"/archive-rc
            }
            warm() {
              (L=$W/state H=$W/home PATH=$W/bin:${pkgs.coreutils}/bin:${pkgs.gawk}/bin:${pkgs.git}/bin
                . "$script"
                warm_dev_shells "$@") >"$W/out" 2>&1 || fail "$row: warm_dev_shells returned non-zero" "$W/out"
            }
            settled() {
              for _ in $(seq 100); do
                [ -s "$W"/state/warm-up.log ] && return
                sleep 0.1
              done
              fail "$row: no line in warm-up.log" "$W"/state/devshell.log
            }
            line() { cat "$W"/state/warm-up.log; }
            ours=$(awk '{print $6}' /proc/self/stat)

            none() {
              row=$1
              shift
              reset 0 0
              warm "$@"
              [ ! -e "$W"/starts ] && [ -z "$(ls -A "$W"/state)" ] || fail "$row: a job started" "$W/out"
              echo "$row: nothing started"
            }
            detached() {
              row=warm-detached
              reset 0 0
              warm "$W"/clone default
              [ ! -e "$W"/state/warm-up.log ] || fail "$row: warm_dev_shells waited for the job" "$W"/state/warm-up.log
              touch "$W"/go
              settled
              [ "$(wc -l <"$W"/starts)" = 1 ] || fail "$row: not one start" "$W"/starts
              printf '%s\n' \
                "/dev/null $W/clone --extra-experimental-features nix-command flakes develop --accept-flake-config --no-write-lock-file .#default --command true" \
                "/dev/null $W/clone --extra-experimental-features nix-command flakes flake archive --accept-flake-config --no-write-lock-file" >"$W"/calls.want
              cut -d' ' -f2- "$W"/calls >"$W"/calls.got
              same "$W"/calls.got "$W"/calls.want
              ! grep -q "^$ours " "$W"/calls || fail "$row: the job ran in setup's session" "$W"/calls
              printf '%s\n' '-k 30 600' '-k 30 900' >"$W"/limits.want
              same "$W"/limits "$W"/limits.want
              line | grep -qE "^[0-9TZ:-]+ clone=$W/clone head=$head nix=2\.35\.4 develop\.default=0/[0-9]+s archive=0/[0-9]+s$" ||
                fail "$row: unexpected line" "$W"/state/warm-up.log
              [ "$(ls -A "$W"/clone)" = .git ] && [ -z "$(${pkgs.git}/bin/git -C "$W"/clone status --porcelain)" ] ||
                fail "$row: the clone changed" "$W"/calls
              echo "$row: one detached job in the clone, develop then archive, both recorded"
            }
            failing() {
              row=warm-failing
              reset 0 7
              touch "$W"/go
              warm "$W"/clone default
              settled
              line | grep -qE " develop\.default=0/[0-9]+s archive=7/[0-9]+s$" || fail "$row: unexpected line" "$W"/state/warm-up.log
              echo "$row: setup returned 0, the archive's failure only in the line"
            }
            timedout() {
              row=warm-timeout
              reset 0 0
              warm "$W"/clone default
              settled
              line | grep -qE " develop\.default=124/[0-9]+s archive=0/[0-9]+s$" || fail "$row: unexpected line" "$W"/state/warm-up.log
              echo "$row: setup returned 0, the timeout only in the line, the archive still ran"
            }
            launchfails() {
              row=warm-launch-fails
              reset 0 0
              touch "$W"/setsid-fails
              warm "$W"/clone default
              [ ! -e "$W"/calls ] && [ ! -e "$W"/state/warm-up.log ] || fail "$row: a part ran" "$W/out"
              has "$W"/state/devshell.log 'setsid refused'
              echo "$row: setup returned 0, the refusal only in devshell.log"
            }
            # A mutant passes when its row fails with the expected message.
            mutant() {
              if (script=$2 && $3) >"$W/$1.out" 2>&1; then
                fail "$1: the $3 row passed against the mutant" "$W/$1.out"
              fi
              has "$W/$1.out" "$4"
              echo "$1: the $3 row fails as expected"
            }

            script=${warmScript}
            none warm-no-clone "" default
            none warm-no-shells "$W"/clone
            detached
            failing
            timedout
            launchfails
            mutant warm-foreground ${foregroundMutant} detached 'warm-detached: warm_dev_shells waited for the job'
            mutant warm-propagating ${propagatingMutant} failing 'warm-failing: warm_dev_shells returned non-zero'
            mutant warm-launch-propagating ${launchMutant} launchfails 'warm-launch-fails: warm_dev_shells returned non-zero'
            touch "$out"
          '';
      };
    };
}
