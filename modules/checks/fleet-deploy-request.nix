# checks.x86_64-linux.fleet-deploy-request: the forced command's parser and
# authorization (pkgs/by-name/fleet-deploy-request), run as built with
# `--parse <requester>` over SSH_ORIGINAL_COMMAND fixtures against a fixture
# configuration. Accepted forms exit 0; each mutant must be refused with
# status 3. Then the forced command itself runs refused requests against a
# fixture forge, with the resolve and cache steps stubbed, and each
# requests.jsonl record must keep every field known when it was refused (F79).
# Then it deploys to the fixture target of _deploy-target.nix, a NixOS host
# (alpha) or a Mac (beta), which runs the commands the deployer gives it. Each
# case has the outcome it must end in; `mutants` lists programs that break one
# rule each, with the case each must fail.
# Holds: a deploy appends one hold line with its closure, 24 h or as long as
# `--hold` asks, through the real deploy-record-append, and reads the record
# after it. An older hold that is unfinished makes it give way (4), as does a
# hand deploy's for as long as it is active, activated or not, and of two
# deploys that start together one does; a finished, expired or released one
# does not. A deploy that does not activate releases its own hold; one whose
# deploy command fails after activating, or on a target whose running system
# then cannot be read, keeps it.
# Waits: it activates only once one read finds no rollback watcher running and
# then comin with nothing in progress and then no switch; comin absent or not running is idle,
# and busy, unreadable or unanswered throughout ends busy, an unanswered read
# within the wait plus the probe timeout. What it waits, there and for the
# start-up step, is counted by the fixture's clock and takes no time.
# Watcher: the command that arms reads the running and the start-up system on
# the target, finds the request's hold active and stops no other watcher; a
# unit that ended failed is named in the first line and cleared. The command
# that activates finds the request's own watcher running and its hold active.
# Either ends the deploy busy while another activation holds
# switch-to-configuration's lock.
# Start-up system: set only after the watcher accepted the confirmation and
# the health check passed, while the target runs the request's closure and no
# hold line follows the request's own, by a step that is stopped when it does
# not end, over a connection that ends too. A target that is not confirmed is
# `rolled-back` (8) only when read back on what it ran, else `unconfirmed` (9).
# Releases against seeded holds append one release line for each active hold
# their caller may release, and only while no deploy holds the host's lock; an
# unfinished hand deploy's hold (session `hand`, which no request may name) is
# released by none.
# A source that refuses an anonymous read and holds the flake in a directory
# deploys that directory's system, by its key file; programs that ignore the
# credential or, for either, the directory fail.
# With requireRelease a deploy takes only what the newest release contains,
# signed by a signer of the configuration; releaseCases names what it refuses
# and what it deploys, and gateMutants the case each must fail.
# A target that answers no SSH ends unreachable (5) before the commit is
# evaluated: none of the resolve, cache and vars stand-ins may run (F83).
# Machine key: a commit is deployed only to a target holding a key it names,
# by the rows of _machine-key-rule.nix, which the gate's check runs too.
# With deploysDarwin false, a deploy of the darwin target is refused (3)
# naming the hand deploy, with no hold line appended and nothing run on it.
# The deploy path itself is exercised by vmTests.x86_64-linux.fleet-deployer.
# fleet-repair, which imports the program, runs over _fleet-repair-cases.nix.
{
  config,
  lib,
  withSystem,
  ...
}:
let
  flakeConfig = config;
in
{
  perSystem =
    {
      pkgs,
      self',
      system,
      ...
    }:
    let
      config = pkgs.writeText "fleet-deploy-fixture.json" (
        builtins.toJSON {
          targets = {
            alpha = {
              class = "nixos";
              deployUser = "root";
            };
            beta = {
              class = "darwin";
              deployUser = "op";
            };
          };
          requesters = {
            op = [
              "alpha"
              "beta"
            ];
            pat = [ "beta" ];
          };
        }
      );
      # The cache check refuses every closure, so a request ends there with
      # its commit and closure resolved.
      closure = "/nix/store/00000000000000000000000000000000-fixture";
      recordConfig = pkgs.writeText "fleet-deploy-record-fixture.json" (
        builtins.toJSON {
          targets.alpha = {
            class = "nixos";
            deployUser = "root";
            targetHost = "root@alpha";
          };
          requesters = {
            op = [ "alpha" ];
            pat = [ ];
          };
          machines = [ "alpha" ];
          slots = 1;
          lockWait = 0;
          probeTimeout = 1;
          cacheStore = "fixture-cache";
          resolveCommand = pkgs.writeShellScript "resolve" ''
            echo '{"closure": "${closure}", "targetHost": "root@alpha"}'
          '';
          cacheCheckCommand = pkgs.writeShellScript "cache-check" "exit 1";
          # alpha answers the probe that precedes evaluation (F83).
          sshCommand = pkgs.writeShellScript "fixture-ssh" "exit 0";
        }
      );
      records = [
        # description, requester, command, jq condition on its record and on
        # $notice, the record rendered by fleet-deploy-notify's notice.jq
        [
          "refused at the cache check keeps commit and closure"
          "op"
          "deploy alpha --session s-1"
          ''.outcome == "refused" and .commit == $head and .closure == "${closure}" and .machine == "alpha" and .session == "s-1" and $notice == "refused: op asked to deploy alpha at \($head) (session s-1): ${closure} is not in fixture-cache: CI has not built it"''
        ]
        [
          "refused at target validation keeps session"
          "op"
          "deploy gamma --session s-2"
          ''.outcome == "refused" and .session == "s-2" and .machine == null and $notice == "refused: op asked to deploy \"gamma\" at main (session s-2): \"gamma\" is not a deploy target"''
        ]
        [
          "refused for a disallowed target keeps session and machine"
          "pat"
          "deploy alpha --session s-3"
          ''.outcome == "refused" and .session == "s-3" and .machine == "alpha" and $notice == "refused: pat asked to deploy alpha at main (session s-3): pat may not deploy alpha"''
        ]
        [
          "a target with ';' and spaces is reported whole"
          "op"
          "deploy magnetite;touch /tmp/canary --session s-4"
          ''.outcome == "refused" and .session == "s-4" and .target == "magnetite;touch /tmp/canary" and .reason == "\"magnetite;touch /tmp/canary\" is not a deploy target" and $notice == "refused: op asked to deploy \"magnetite;touch /tmp/canary\" at main (session s-4): \"magnetite;touch /tmp/canary\" is not a deploy target"''
        ]
        [
          "a target with a command substitution is reported whole"
          "op"
          "deploy magnetite$(touch /tmp/canary)"
          ''.outcome == "refused" and .reason == "\"magnetite$(touch /tmp/canary)\" is not a deploy target" and $notice == "refused: op asked to deploy \"magnetite$(touch /tmp/canary)\" at main (session none): \"magnetite$(touch /tmp/canary)\" is not a deploy target"''
        ]
        [
          "a command outside printable ASCII is malformed"
          "op"
          "deploy alphé --session s-5"
          ''.outcome == "refused" and .reason == "malformed command" and .target == null and $notice == "refused: op asked to deploy ? at main (session none): malformed command"''
        ]
        [
          "a command with a control character is malformed"
          "op"
          "deploy al\tpha"
          ''.outcome == "refused" and .reason == "malformed command" and .target == null''
        ]
        [
          "a hold over 72 hours is refused before anything is resolved"
          "op"
          "deploy alpha --session s-6 --hold 73"
          ''.outcome == "refused" and .reason == "--hold takes a whole number of hours from 1 to 72" and .commit == null and .hold == null and $notice == "refused: op asked to deploy ? at main (session s-6): --hold takes a whole number of hours from 1 to 72"''
        ]
      ];
      append = lib.getExe self'.packages.deploy-record-append;
      deployingHost = import ./_deploying-host.nix { inherit pkgs lib; };
      inherit (deployingHost) cominState cominBusy;
      fixtureTarget = import ./_deploy-target.nix {
        inherit
          pkgs
          lib
          deployingHost
          append
          ;
      };
      machineKeyRule = import ./_machine-key-rule.nix { inherit pkgs lib; };
      # How the program words each refusal of the rule.
      keyRefusals = {
        noneInCommon = "not a key sops/machines/alpha/key.json names";
        noKeyFile = "root@alpha holds no readable key in ";
        unparsedKeyFile = "root@alpha holds no readable key in ";
        noIdentity = "root@alpha holds no readable key in ";
        emptyKeyJson = "sops/machines/alpha/key.json names no key";
        noKeyJson = "the commit names no readable machine key for alpha";
        keyJsonNotJson = "the commit names no readable machine key for alpha";
      };
      previousClosure = fixtureTarget.system "previous";
      deployedClosure = fixtureTarget.system "deployed";
      # What a deploy other than the request's activates.
      laterClosure = fixtureTarget.system "later";
      program = "${self'.packages.fleet-deploy-request}/bin/.fleet-deploy-request-wrapped";
      idleWait = lib.getExe self'.packages.comin-idle-wait;
      token = "fixture-token";
      privateForge = import ./_private-forge.nix { inherit pkgs; };
      movedSource = import ./_moved-source.nix {
        config = flakeConfig;
        inherit lib withSystem;
        credential = "${pkgs.writeText "fixture-token" token}";
      };
      # The closure the flake a reference names has: the file beside it.
      resolveInTree = pkgs.writeShellScript "resolve-in-tree" ''
        tree=''${1#git+file://}
        directory=.
        case $tree in *"&dir="*) directory=''${tree##*&dir=} ;; esac
        echo "{\"closure\": \"$(cat "''${tree%%\?*}/$directory/closure")\", \"targetHost\": \"root@alpha\"}"
      '';
      # clan reads the vars of the directory a path: reference names.
      varsInDirectory = pkgs.writeShellScript "vars-in-directory" ''
        case $1 in path:/*) grep -qxF ${deployedClosure} "''${1#path:}/closure" ;; *) exit 1 ;; esac
      '';
      # name -> { the text replaced; its replacement; the outcome it ends in }.
      sourceMutants = {
        withoutCredential = {
          from = '', **self.config["source"]["environment"]}'';
          to = "}";
          ends = ''.outcome == "failed" and (.reason | contains("fetch")) and .closure == null'';
        };
        evaluatesTop = {
          from = ''f"&dir={directory}"'';
          to = ''""'';
          ends = ''.closure == "${laterClosure}"'';
        };
        keyFromTop = {
          from = ''posixpath.join(self.config["source"]["directory"], "sops/machines"'';
          to = ''posixpath.join("sops/machines"'';
          ends = ''.outcome == "refused" and (.reason | contains("not a key sops/machines/alpha/key.json names"))'';
        };
        varsOfTop = {
          from = ''f"path:{tree}/{directory}"'';
          to = ''f"path:{tree}"'';
          ends = ''.outcome == "refused" and (.reason | contains("clan vars check failed"))'';
        };
        varsByGit = {
          from = "self.vars_check(clan_ref(tree, commit, directory))";
          to = "self.vars_check(ref)";
          ends = ''.outcome == "refused" and (.reason | contains("clan vars check failed"))'';
        };
      };
      # name -> { the forge's branch `deploy`; the commit requested, "" for
      # none; what the record must say }. m1, m2 and m3 are main's commits, and
      # $release the head of `deploy`.
      refusedFor = said: ''.outcome == "refused" and .closure == null and (.reason | contains(${said}))'';
      deployedAt = commit: ''.outcome == "deployed" and .commit == $'' + commit;
      releaseCases = {
        unnamed = {
          deploy = "release $m1 signer";
          ends = deployedAt "m1";
        };
        atOnce = {
          deploy = "release $m1 signer 'Servers: all at once'";
          ends = deployedAt "m1";
        };
        older = {
          deploy = "release $m2 signer";
          request = "$m1";
          ends = deployedAt "m1";
        };
        newer = {
          deploy = "release $m1 signer";
          request = "$m2";
          ends = refusedFor "$m1[:12]";
        };
        # A commit that is no release stands on one and names a newer commit.
        stray = {
          deploy = "stray";
          ends = deployedAt "m1";
        };
        strayAsked = {
          deploy = "stray";
          request = "$m3";
          ends = refusedFor ''"not released: the newest release is of main"'';
        };
        unmerged = {
          deploy = "release $side signer";
          ends = refusedFor ''"not merged into main"'';
        };
        unsigned = {
          deploy = "release $m3";
          ends = refusedFor ''" holds no release signed by a key"'';
        };
        # Signed by a key that main's own tree lists.
        offered = {
          deploy = "release $m3 other";
          request = "$m3";
          ends = refusedFor ''" holds no release signed by a key"'';
        };
        nameless = {
          deploy = "nameless";
          ends = refusedFor ''" holds no release signed by a key"'';
        };
        missing = {
          deploy = "true";
          request = "$m1";
          ends = refusedFor ''"no branch deploy"'';
        };
        off = {
          deploy = "true";
          require = false;
          ends = deployedAt "m3";
        };
      };
      gateMutants = {
        signersOffered = {
          from = ''released(head, self.config["allowedSigners"])'';
          to = ''released(head, (Path(self.state / "offered").write_text(output(["git", "show", "refs/heads/main:allowed-signers"])), str(self.state / "offered"))[1])'';
          case = "offered";
        };
        unverified = {
          from = ''released(head, self.config["allowedSigners"])'';
          to = ''(__import__("deploy_branch").main_of(head), [])'';
          case = "unsigned";
        };
        strayBelieved = {
          from = ''released(head, self.config["allowedSigners"])'';
          to = ''(__import__("deploy_branch").main_of(head), [])'';
          case = "stray";
        };
        missingUnchecked = {
          from = ''if self.config["requireRelease"] else None'';
          to = ''if self.config["requireRelease"] and deploy else None'';
          case = "missing";
        };
        headOfMain = {
          from = "commit = release or head";
          to = "commit = head";
          case = "unnamed";
        };
        newerTaken = {
          from = "if release and run(";
          to = "if False and run(";
          case = "newer";
        };
        settingIgnored = {
          from = ''if self.config["requireRelease"] else None'';
          to = "";
          case = "off";
        };
      };
      releaseCase =
        name:
        {
          deploy,
          request ? "",
          require ? true,
          ends,
        }:
        ''
          releaseCase_${name}() {
            gate_case "$1" "$2" ${lib.boolToString require} "deploy alpha ${request}" ${deploy}
            jq -e --arg release "$release" --arg m1 "$m1" --arg m3 "$m3" ${lib.escapeShellArg ends} <<<"$line" >/dev/null \
              && { [ "$(jq -r .outcome <<<"$line")" = deployed ] || [ ! -e "$c/contacted" ]; }
          }
        '';
      # The hold the request wrote: exactly one line naming it, its fields,
      # and its length (until less ts, within the time the request took to
      # append it).
      holdCheck = pkgs.writeText "hold-check.jq" ''
        def t: sub("\\.[0-9]+Z$"; "Z") | fromdateiso8601;
        [.[] | select(.kind == "hold" and .hold == $id)]
        | length == 1
          and (.[0] | .host == $host and .by == "op" and .commit == $head and .closure == "${deployedClosure}"
            and .session == (if $session == "" then null else $session end)
            and ((.until | t) - (.ts | t) - $hours * 3600 | . <= 1 and . >= -1 - $took))
      '';
      deploySettings = {
        targets = {
          alpha = {
            class = "nixos";
            deployUser = "root";
            targetHost = "root@alpha";
          };
          beta = {
            class = "darwin";
            deployUser = "op";
            targetHost = "op@beta";
          };
        };
        requesters = {
          op = [
            "alpha"
            "beta"
          ];
          pat = [ ];
        };
        machines = [
          "alpha"
          "beta"
        ];
        slots = 1;
        lockWait = 1;
        probeTimeout = 1;
        settle = 0;
        confirmWindow = 0;
        rollbackGrace = 0;
        activationWait = 60;
        startUpTimeout = 3;
        startUpGrace = 1;
        cominWait = 12;
        # The darwin fixture stands for a fleet in which Macs are deployed.
        deploysDarwin = true;
        cacheStore = "fixture-cache";
        inherit (fixtureTarget) agePackage;
        resolveCommand = pkgs.writeShellScript "resolve" ''
          case $2 in alpha) host=root@alpha ;; *) host=op@$2 ;; esac
          echo "{\"closure\": \"${deployedClosure}\", \"targetHost\": \"$host\"}"
        '';
        cacheCheckCommand = pkgs.writeShellScript "cache-check" "exit 0";
        varsCheckCommand = pkgs.writeShellScript "vars-check" "exit 0";
        sshCommand = fixtureTarget.ssh;
      };
      deployConfig = pkgs.writeText "fleet-deploy-deploy-fixture.json" (builtins.toJSON deploySettings);
      repairs = import ./_fleet-repair-cases.nix {
        inherit
          pkgs
          lib
          self'
          target
          previousClosure
          deployedClosure
          machineKeyRule
          ;
        inherit (fixtureTarget) clock;
        deployConfig = deploySettings;
      };
      # An asleep target (F83): every SSH attempt fails, and each evaluating
      # step records that it ran. The request must end unreachable (5) with
      # none of them run, i.e. before the commit is evaluated.
      unreachableConfig = pkgs.writeText "fleet-deploy-unreachable-fixture.json" (
        builtins.toJSON {
          targets.alpha = {
            class = "nixos";
            deployUser = "root";
            targetHost = "root@alpha";
          };
          requesters = {
            op = [ "alpha" ];
            pat = [ ];
          };
          machines = [ "alpha" ];
          slots = 1;
          lockWait = 0;
          probeTimeout = 1;
          cacheStore = "fixture-cache";
          resolveCommand = pkgs.writeShellScript "resolve" ''
            echo resolve >>"$HOME/evaluated"
            echo '{"closure": "${closure}", "targetHost": "root@alpha"}'
          '';
          cacheCheckCommand = pkgs.writeShellScript "cache-check" ''echo cache-check >>"$HOME/evaluated"'';
          varsCheckCommand = pkgs.writeShellScript "vars-check" ''echo vars-check >>"$HOME/evaluated"'';
          sshCommand = pkgs.writeShellScript "fixture-ssh-asleep" "exit 255";
        }
      );
      ahead = "2099-01-01T00:00:00.000Z";
      stamp = "2026-11-30T12:00:00.000Z";
      holdLine =
        host: id: by: session: until:
        builtins.toJSON (
          {
            inherit host by until;
            kind = "hold";
            hold = id;
            commit = "0123abc";
            closure = laterClosure;
            ts = stamp;
          }
          // lib.optionalAttrs (session != null) { inherit session; }
        );
      releaseLine =
        host: id:
        builtins.toJSON {
          inherit host;
          kind = "release";
          release = id;
          by = "op";
          ts = stamp;
        };
      activationLine =
        host: closure:
        builtins.toJSON {
          inherit host closure;
          kind = "activation";
          ts = stamp;
        };
      # Shell for a hook: append lines to the target's record.
      appends = lines: ''
        printf '%s\n' ${lib.escapeShellArgs lines} >>"$STATE/record"
      '';
      ownHold = ''$(jq -rs '[.[] | select(.kind == "hold")][-1].hold' "$STATE/record")'';
      releaseOwn = ''
        ${append} --file "$STATE/record" "{\"host\":\"alpha\",\"kind\":\"release\",\"release\":\"${ownHold}\",\"by\":\"root on alpha\"}"
      '';
      # Another activation holds its lock past the end of the case.
      switching = ''
        exec 8>"$STATE/switch.lock"
        flock -n 8
        sleep 3600 </dev/null >/dev/null 2>&1 &
      '';
      switchingOutcome = ''.outcome == "busy" and (.id as $id | .reason == "another activation is running on root@alpha (it holds /run/nixos/switch-to-configuration.lock), so nothing was activated; hold \($id) is released")'';
      # Cases a mutant of the program must fail, each also run against the
      # program itself.
      setAside = {
        rolledBack = {
          description = "a failed confirmation back on the previous closure is rolled back and leaves the start-up system alone";
          class = "nixos";
          scenario = "rolls-back";
          status = 8;
          outcome = ''.outcome == "rolled-back" and .reason == "root@alpha was not confirmed on ${deployedClosure} and returned to ${previousClosure}; the deployer did not make it the start-up system"'';
        };
        windowEnded = {
          description = "a watcher that refuses the confirmation leaves the start-up system alone";
          class = "nixos";
          scenario = "stays";
          status = 9;
          outcome = ''.outcome == "unconfirmed" and (.reason | contains("still runs the deployed ${deployedClosure}"))'';
        };
        unhealthy = {
          description = "an unhealthy system keeps running and is not the start-up system";
          class = "nixos";
          services = "broken.service loaded failed failed fixture";
          status = 7;
          outcome = ''.outcome == "unhealthy" and .reason == "failed unit broken.service; ${deployedClosure} is not the start-up system: a restart returns root@alpha to ${previousClosure}"'';
        };
        # A restart ends the watcher and every other unit.
        watcherGone = {
          description = "a target whose watcher ended between the arming and the activation is not activated";
          class = "nixos";
          hooks.before-activation = ''rm -f "$STATE"/units/*'';
          status = 6;
          activates = false;
          arms = true;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the request's rollback watcher fleet-deploy-watch-\($id) no longer runs on root@alpha, as after a restart, so nothing was activated; hold \($id) is released")'';
        };
        releasedBeforeActivation = {
          description = "a hold released between the arming and the activation stops the activation";
          class = "nixos";
          hooks.before-activation = releaseOwn;
          released = false;
          status = 6;
          activates = false;
          arms = true;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the request's hold \($id) was released or expired on root@alpha before the activation, so nothing was activated")'';
        };
        releasedBeforeArming = {
          description = "a hold released before the arming arms and activates nothing";
          class = "nixos";
          hooks.before-arm = releaseOwn;
          released = false;
          status = 6;
          activates = false;
          outcome = ''.outcome == "failed" and (.id as $id | .reason == "the request's hold \($id) was released or expired on root@alpha before the activation, so nothing was activated")'';
        };
        switchingAtArming = {
          description = "another activation running at the arming ends the deploy busy, with no watcher started";
          class = "nixos";
          hooks.before-arm = switching;
          status = 4;
          activates = false;
          outcome = switchingOutcome;
        };
        switchingAtActivation = {
          description = "another activation running at the activation ends the deploy busy and stops its watcher";
          class = "nixos";
          hooks.before-activation = switching;
          status = 4;
          activates = false;
          arms = true;
          outcome = switchingOutcome;
        };
        stepHangs = {
          description = "a start-up step that does not end is stopped";
          class = "nixos";
          fail = "boot-hangs";
          status = 6;
          startsFrom = deployedClosure;
          boots = previousClosure;
          outcome = ''.outcome == "failed" and .reason == "root@alpha runs ${deployedClosure}, confirmed and healthy, but the step that makes it the start-up system did not end within 3 s and was stopped, so whether root@alpha starts from it is unknown"'';
        };
        stepSilent = {
          description = "a start-up step whose connection never answers ends the request";
          class = "nixos";
          hooks.before-start-up = ''touch "$STATE/never"'';
          status = 6;
          startsFrom = previousClosure;
          outcome = ''.outcome == "failed" and .reason == "root@alpha runs ${deployedClosure}, confirmed and healthy, but the step that makes it the start-up system gave no answer within 8 s, so whether root@alpha starts from it is unknown"'';
        };
        laterReleased = {
          description = "a later deploy's hold, released already, keeps the start-up system as it was";
          class = "nixos";
          hooks.before-start-up = appends [
            (holdLine "alpha" "defdefdefdef" "cameron" "hand" ahead)
            (releaseLine "alpha" "defdefdefdef")
          ];
          status = 6;
          startsFrom = previousClosure;
          outcome = ''.outcome == "failed" and .reason == "root@alpha runs ${deployedClosure}, confirmed and healthy, but it is not the start-up system, because a later deploy took over: hold defdefdefdef, set by cameron (session hand), follows this request's; when that deploy did not activate, ask for this one again"'';
        };
        otherSystem = {
          description = "a target that no longer runs the request's closure keeps its start-up system";
          class = "nixos";
          hooks.before-start-up = ''ln -sfn ${laterClosure} "$STATE/current"'';
          status = 6;
          startsFrom = previousClosure;
          outcome = ''.outcome == "failed" and .reason == "${deployedClosure} was confirmed and healthy on root@alpha, but is not its start-up system, because a later deploy took over: root@alpha runs ${laterClosure}"'';
        };
        # The hold lands once the command that reads the last hold has ended.
        laterDuring = {
          description = "a hold appended after the start-up step does not stop it";
          class = "nixos";
          hooks.after-hold-read = ''
            [ ! -e "$STATE/landed" ] || exit 0
            touch "$STATE/landed"
            echo "LATER HOLD" >>"$STATE/commands"
            ${appends [ (holdLine "alpha" "defdefdefdef" "cameron" "hand" ahead) ]}
          '';
          outcome = ''.outcome == "deployed"'';
          also = ''awk '/^LATER HOLD$/ { h = NR } /^SET / { s = NR } END { exit !(s && s < h) }' "$t/commands"'';
        };
        changedBeforeArming = {
          description = "the watcher is armed with what the target runs at the arming";
          class = "nixos";
          hooks.before-arm = ''ln -sfn ${laterClosure} "$STATE/current"'';
          running = laterClosure;
          outcome = ''.outcome == "deployed" and .previous == "${laterClosure}"'';
        };
        failedWatcher = {
          description = "a watcher unit that ended failed is named first and cleared";
          class = "nixos";
          failedWatcher = "fleet-deploy-watch-eeeeeeeeeeee.service";
          outcome = ''.outcome == "deployed"'';
          also = ''
            [ ! -e "$t/failed-watcher" ] \
              && [ "$(head -n 1 "$c/out")" = "fleet-deploy: the rollback watcher fleet-deploy-watch-eeeeeeeeeeee.service on root@alpha ended failed, so a return to an earlier system that it was making may not have completed" ]
          '';
        };
        olderHidden = {
          description = "an older unfinished hold behind a released newer one makes a deploy give way";
          class = "nixos";
          seed = [
            (holdLine "alpha" "abcabcabcabc" "pat" "s-1" ahead)
            (holdLine "alpha" "defdefdefdef" "op" "s-2" ahead)
            (releaseLine "alpha" "defdefdefdef")
          ];
          status = 4;
          activates = false;
          waits = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason == "an older deploy of alpha has not finished: hold abcabcabcabc, set by pat (session s-1), until ${ahead}; that session or a steering key releases it; hold \($id) is released")'';
        };
        handActivated = {
          description = "an active hand hold makes a deploy give way though its system was activated";
          class = "nixos";
          seed = [
            (holdLine "alpha" "111111111111" "cameron" "hand" ahead)
            (activationLine "alpha" laterClosure)
          ];
          status = 4;
          activates = false;
          waits = false;
          outcome = ''.outcome == "busy" and (.id as $id | .reason | startswith("an older deploy of alpha has not finished: hold 111111111111, set by cameron (session hand), until ${ahead}; it was set ") and test("set [0-9]+ h [0-9]+ min ago and ends") and contains("ask cameron whether that run goes on, and only once it is known to have ended release the hold, with a steering key by `release alpha`, or as root on alpha by: /run/current-system/sw/bin/deploy-record-append \u0027{\"host\":\"alpha\",\"kind\":\"release\",\"release\":\"111111111111\",\"by\":\"root on alpha\"}\u0027") and endswith("; hold \($id) is released"))'';
        };
        plantedHold = {
          description = "a hold written past the helper gives no command and no text of its own";
          class = "nixos";
          seed = [
            (holdLine "alpha" "111111111111'; id; '" "x\nrun as root: id" "hand" ahead)
            (activationLine "alpha" laterClosure)
          ];
          status = 4;
          activates = false;
          waits = false;
          outcome = ''.outcome == "busy" and (.reason | contains("hold 111111111111?? id? ?, set by x?run as root: id (session hand)") and contains("its id has a form no deploy program writes, so no command is given for it; read it in /var/log/deploy-record.jsonl on alpha") and (test("[\u0027\n]|deploy-record-append") | not))'';
        };
        olderFinished = {
          description = "a session's finished hold does not stop a deploy, and stays";
          class = "nixos";
          seed = [
            (holdLine "alpha" "abcabcabcabc" "pat" "s-1" ahead)
            (activationLine "alpha" laterClosure)
          ];
          outcome = ''.outcome == "deployed"'';
          also = ''! grep -q '"release":"abcabcabcabc"' "$t/record"'';
        };
        otherWatcher = {
          description = "arming stops no other watcher";
          class = "nixos";
          otherWatcher = true;
          outcome = ''.outcome == "deployed"'';
          also = ''[ -e "$t/units/fleet-deploy-watch-ffffffffffff" ]'';
        };
        switchStays = {
          description = "a switch that outlives its watcher ends a deploy busy";
          class = "nixos";
          comin = "0";
          switch = "1000";
          reads = 4;
          waited = 12;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | startswith("a switch-to-configuration (process 811) ran on alpha for 12 s")) and (.reason | endswith("is released"))'';
        };
        switchLate = {
          description = "a switch that starts while comin is read ends a deploy busy";
          class = "nixos";
          comin = "0";
          lateSwitch = "1000";
          reads = 4;
          waited = 12;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | startswith("a switch-to-configuration (process 811) ran on alpha for 12 s"))'';
        };
        switchFree = {
          description = "a lock on another file and a try of the switch lock hold up no deploy";
          class = "nixos";
          comin = "0";
          switch = "0";
          outcome = ''.outcome == "deployed"'';
        };
        cominUnreadable = {
          description = "an unreadable comin status is busy, not idle";
          comin = "unreadable";
          reads = 4;
          waited = 12;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | contains("an unreadable comin status")) and (.reason | endswith("is released"))'';
        };
        # A comin holding its lock: the one read ends after probeTimeout plus
        # cominWait, 13 s, not 30 s after the probe.
        cominSilent = {
          description = "a comin status that never answers ends busy within the wait";
          comin = "hangs";
          waited = 13;
          status = 4;
          activates = false;
          outcome = ''.outcome == "busy" and (.reason | contains("an unanswered comin status")) and (.reason | endswith("is released"))'';
        };
      };
      stepOf = "self.start_from(machine, target, closure, startup)";
      watcherCheck = ''f"systemctl is-active --quiet {self.watcher} || exit {NO_WATCHER}; "'';
      mutants = [
        {
          name = "takes an unreadable comin status for idle";
          case = setAside.cominUnreadable;
          idleWait = true;
          from = ''${"        "}return "an unreadable comin status"'';
          to = "        return None";
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "reads no switch";
          case = setAside.switchStays;
          idleWait = true;
          from = "found == ([], None, None)";
          to = "found[:2] == ([], None)";
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "reads the switch before comin";
          case = setAside.switchLate;
          idleWait = true;
          from = ''STATUS = f'{WATCHERS}; echo "{SEPARATOR}"; {COMIN_STATUS}; echo; echo "{SWITCH_SEPARATOR}"; {SWITCH}'';
          to = ''STATUS = f'{WATCHERS}; switch=$({SWITCH}); echo "{SEPARATOR}"; {COMIN_STATUS}; echo; echo "{SWITCH_SEPARATOR}"; [ -z "$switch" ] || echo "$switch"'';
          shows = "[ \"$(cat \"$t/waited\")\" != 12 ]";
        }
        {
          name = "compares the inode of the switch lock alone";
          case = setAside.switchFree;
          idleWait = true;
          from = "fields[5:6] == [held]";
          to = "fields[5].split(':')[2] == held.split(':')[2]";
          shows = "! grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "takes a try of the switch lock for a switch";
          case = setAside.switchFree;
          idleWait = true;
          from = ''and fields[3:4] == ["WRITE"]'';
          to = "";
          shows = "! grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "reads comin past the wait";
          case = setAside.cominSilent;
          idleWait = true;
          from = "min(MARGIN, left)";
          to = "MARGIN";
          shows = "[ \"$(cat \"$t/waited\")\" = 31 ]";
        }
        {
          name = "makes the system the start-up system before the settle period";
          case = setAside.rolledBack;
          from = "say(f\"activated; settling {self.config['settle']} s\")";
          to = stepOf;
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "confirms by creating the file";
          case = setAside.windowEnded;
          from = ''f"{self.armed}/sw/bin/{WATCHER} --confirm {self.id}"'';
          to = ''f"touch /run/fleet-deploy/{self.id}.confirmed"'';
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "takes the start-up step before the health check";
          case = setAside.unhealthy;
          from = "problems = self.health(machine, target, closure)";
          to = "${stepOf}; problems = self.health(machine, target, closure)";
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "does not look for its watcher";
          case = setAside.watcherGone;
          from = watcherCheck;
          to = ''""'';
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "looks for its watcher in an earlier command";
          case = setAside.watcherGone;
          from = "        name = f\"fleet-deploy-switch-{self.id}\"\n";
          to = ''
            ${"        "}name = f"fleet-deploy-switch-{self.id}"
            ${"        "}self.refused(self.script(machine, target, ${watcherCheck}).returncode, target, closure)
          '';
          and = [
            {
              from = "            ${watcherCheck}\n            f\"{self.still_held()}";
              to = "            f\"{self.still_held()}";
            }
          ];
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "activates without reading its hold";
          case = setAside.releasedBeforeActivation;
          from = ''f"{self.still_held()} || exit {HOLD_ENDED}; {NO_SWITCH}; {start}"'';
          to = ''f"{NO_SWITCH}; {start}"'';
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "arms without reading its hold";
          case = setAside.releasedBeforeArming;
          from = ''commands = (f"{self.still_held()} || exit {HOLD_ENDED}; "'';
          to = ''commands = (""'';
          shows = "grep -q '^ARMED ' \"$t/commands\"";
        }
        {
          name = "arms beside another activation";
          case = setAside.switchingAtArming;
          from = ''free = f"{NO_SWITCH}; "'';
          to = ''free = ""'';
          shows = "grep -q '^ARMED ' \"$t/commands\"";
        }
        {
          name = "activates beside another activation";
          case = setAside.switchingAtActivation;
          from = "{NO_SWITCH}; {start}";
          to = "{start}";
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "gives the start-up step no bound";
          case = setAside.stepHangs;
          from = " -p RuntimeMaxSec={limit} -p TimeoutStopSec={grace}";
          to = "";
          shows = "jq -e '.reason | contains(\"gave no answer\")' <<<\"$line\" >/dev/null";
        }
        {
          name = "waits for the start-up step's answer without end";
          case = setAside.stepSilent;
          from = "text=True, timeout=answer)";
          to = "text=True)";
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "looks only for active later holds";
          case = setAside.laterReleased;
          from = "{RECORD} | tail -n 1)";
          to = ''{RECORD} | while read -r l; do i=$(echo \"$l\" | jq -r .hold); grep -q \"\\\"release\\\":\\\"$i\\\"\" {RECORD} || echo \"$l\"; done | tail -n 1)'';
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "does not read the running system before the start-up step";
          case = setAside.otherSystem;
          from = ''[ \"$running\" = {closure} ] ||'';
          to = "true ||";
          shows = "grep -q '^SET ' \"$t/commands\"";
        }
        {
          name = "checks in one command and sets the start-up system in another";
          case = setAside.laterDuring;
          from = "            f\"begin=";
          to = ''
            ${"            "}"exit 0")
            ${"        "}done = self.script(machine, target, commands)
            ${"        "}commands = self.locked(
            ${"            "}f"begin='';
          shows = ''awk '/^LATER HOLD$/ { h = NR } /^SET / { s = NR } END { exit !(h && h < s) }' "$t/commands"'';
        }
        {
          name = "arms with what an earlier connection read";
          case = setAside.changedBeforeArming;
          from = "running=$(readlink -f {SYSTEM}) && startup";
          to = "running={self.early} && startup";
          and = [
            {
              from = "warned = self.failed_watchers(machine, declared)";
              to = "self.early = self.running(declared); warned = self.failed_watchers(machine, declared)";
            }
          ];
          shows = "grep -q '^ARMED .* ${previousClosure} ${previousClosure}$' \"$t/commands\"";
        }
        {
          name = "clears a failed watcher silently";
          case = setAside.failedWatcher;
          from = "            self.warn_failed_watcher(declared, unit)";
          to = "            pass";
          shows = "! grep -q 'may not have completed' \"$c/out\"";
        }
        {
          name = "gives way only to the newest older hold";
          case = setAside.olderHidden;
          from = "for i in active_holds(lines) if i < own and";
          to = ''for i in active_holds(lines) if i == max(j for j in range(own) if lines[j].get("kind") == "hold") and'';
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "gives a command for any id";
          case = setAside.plantedHold;
          from = ''if not HOLD_ID.fullmatch(str(h.get("hold"))):'';
          to = "if False:";
          shows = "grep -q 'deploy-record-append.*111111111111' \"$c/state/requests.jsonl\"";
        }
        {
          name = "shows a hold's texts as they stand";
          case = setAside.plantedHold;
          from = ''return re.sub(r"[^A-Za-z0-9 ._@+:-]", "?", str(value))[:128]'';
          to = "return str(value)";
          shows = "jq -se 'last.reason | contains(\"x\\nrun as root\")' \"$c/state/requests.jsonl\" >/dev/null";
        }
        {
          name = "takes a hand hold for finished once its system was activated";
          case = setAside.handActivated;
          from = ''lines[i].get("session") == HAND or '';
          to = "";
          shows = "grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "gives way to a finished hold";
          case = setAside.olderFinished;
          from = ''and (lines[i].get("session") == HAND or not finished(lines, i))'';
          to = "";
          shows = "! grep -qx DEPLOY \"$t/commands\"";
        }
        {
          name = "stops every watcher when it arms";
          case = setAside.otherWatcher;
          from = ''clear = (f"for unit in'';
          to = ''clear = (f"systemctl stop '{WATCHER}-*'; for unit in'';
          shows = "[ ! -e \"$t/units/fleet-deploy-watch-ffffffffffff\" ]";
        }
      ];
      # The mutant's program at $TMPDIR/<path>.
      mutate =
        path: mutant:
        lib.concatMapStrings (edit: ''
          substituteInPlace "$TMPDIR/${path}" --replace-fail ${lib.escapeShellArg edit.from} ${lib.escapeShellArg edit.to}
        '') ([ { inherit (mutant) from to; } ] ++ mutant.and or [ ]);
      deploys =
        lib.attrValues setAside
        ++ [
          {
            description = "a confirmed, healthy deploy is the start-up system";
            class = "nixos";
            # What an activation that ended leaves.
            hooks.before-arm = '': >"$STATE/switch.lock"'';
            outcome = ''.outcome == "deployed" and .reason == "alpha runs ${deployedClosure} and starts from it" and .previous == "${previousClosure}"'';
            # Nothing touches the start-up system before the confirmation.
            also = ''awk '/^DEPLOY$/ { d = NR } /^CONFIRM / { c = NR } /^SET / { s = NR } /^BOOT / { b = NR } END { exit !(d < c && c < s && s < b) }' "$t/commands"'';
          }
          {
            description = "a failing system profile leaves the start-up system alone";
            class = "nixos";
            fail = "profile";
            status = 6;
            startsFrom = previousClosure;
            outcome = ''.outcome == "failed" and .reason == "root@alpha runs ${deployedClosure}, confirmed and healthy, but nix-env --set failed; ${deployedClosure} is not the start-up system: a restart returns root@alpha to ${previousClosure}"'';
          }
          {
            description = "a failing boot entry ends failed, naming the step";
            class = "nixos";
            fail = "boot";
            status = 6;
            boots = previousClosure;
            outcome = ''.outcome == "failed" and .reason == "root@alpha runs ${deployedClosure}, confirmed and healthy, but switch-to-configuration boot failed: the system profile names it and the boot entry may still name another system"'';
          }
          {
            description = "a hold appended while the deploy settles is not an unhealthy deploy";
            class = "nixos";
            after = holdLine "alpha" "defdefdefdef" "cameron" "hand" ahead + "\n";
            status = 6;
            startsFrom = previousClosure;
            outcome = ''.outcome == "failed" and (.reason | contains("a later deploy took over: hold defdefdefdef, set by cameron (session hand)"))'';
          }
          {
            description = "a deploy during a hand deploy gives way, with nothing run on the target";
            seed = [ (holdLine "beta" "111111111111" "cameron" "hand" ahead) ];
            status = 4;
            activates = false;
            waits = false;
            outcome = ''.outcome == "busy" and (.id as $id | .reason | startswith("an older deploy of beta has not finished: hold 111111111111, set by cameron (session hand), until ${ahead}; it was set ") and endswith(" min ago and ends with that hand deploy, or when it expires; ask cameron whether that run goes on; hold \($id) is released"))'';
          }
          {
            description = "an older hold without a closure is unfinished";
            class = "nixos";
            seed = [
              ''{"host":"alpha","kind":"hold","hold":"abcabcabcabc","by":"op","commit":"c","until":"${ahead}","ts":"${stamp}"}''
              (activationLine "alpha" laterClosure)
            ];
            status = 4;
            activates = false;
            waits = false;
            outcome = ''.outcome == "busy" and (.reason | contains("hold abcabcabcabc, set by op (session none)"))'';
          }
          {
            description = "a watcher that cannot be armed ends the deploy";
            class = "nixos";
            fail = "arm";
            status = 6;
            activates = false;
            outcome = ''.outcome == "failed" and (.id as $id | .reason == "could not arm the rollback watcher on the target; hold \($id) is released")'';
          }
          {
            description = "a watcher that ended between the arming and the activation stops a Mac's activation too";
            hooks.before-activation = ''rm -f "$STATE/watch/request"'';
            status = 6;
            activates = false;
            arms = true;
            outcome = ''.outcome == "failed" and (.reason | contains("no longer runs on op@beta"))'';
          }
          {
            description = "a confirmed deploy is deployed, with a 24 h hold on a host without comin";
            outcome = ''.outcome == "deployed" and .hours == 24 and .hold == .id'';
          }
          {
            description = "a confirmed deploy followed by hold and release lines is deployed";
            outcome = ''.outcome == "deployed"'';
            after = ''
              {"host":"beta","kind":"hold","hold":"abcabcabcabc","by":"op","session":"s","commit":"c","until":"2026-12-01T12:00:00.001Z","ts":"2026-11-30T12:00:00.001Z"}
              {"host":"beta","kind":"release","release":"abcabcabcabc","by":"op","ts":"2026-11-30T12:00:00.002Z"}
            '';
          }
          {
            description = "a later line carrying another closure, then a hold line, is unhealthy";
            status = 7;
            outcome = ''.outcome == "unhealthy" and (.reason | contains("names another closure"))'';
            after = ''
              {"host":"beta","kind":"activation","closure":"${previousClosure}","ts":"2026-11-30T12:00:00.001Z"}
              {"host":"beta","kind":"hold","hold":"abcabcabcabc","by":"op","session":"s","commit":"c","until":"2026-12-01T12:00:00.002Z","ts":"2026-11-30T12:00:00.002Z"}
            '';
          }
          {
            description = "a failed confirmation on the deployed closure is not rolled back";
            scenario = "stays";
            status = 9;
            outcome = ''.outcome == "unconfirmed" and (.reason | contains("${deployedClosure}"))'';
          }
          {
            description = "a failed confirmation of a Mac back on the previous closure is rolled back";
            scenario = "rolls-back";
            status = 8;
            outcome = ''.outcome == "rolled-back" and (.reason | contains("${previousClosure}"))'';
          }
          {
            description = "--hold 72 writes a 72 h hold";
            command = "deploy beta --hold 72 --session s-72";
            session = "s-72";
            hours = 72;
            comin = "0";
            outcome = ''.outcome == "deployed" and .hours == 72 and .session == "s-72"'';
          }
          {
            description = "a host whose comin does not run is idle";
            comin = "not-running";
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a Mac without the watcher installed is idle, and not activated";
            comin = "0";
            watchInstalled = false;
            status = 6;
            activates = false;
            outcome = ''.outcome == "failed" and (.reason | startswith("op@beta declares no rollback watcher job"))'';
          }
          {
            description = "comin busy for two reads is waited for, then the deploy proceeds";
            comin = "2";
            reads = 3;
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "comin busy throughout ends busy and releases its own hold";
            comin = "1000";
            reads = 4;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.reason | contains("a build and a deployment")) and (.id as $id | .reason | endswith("hold \($id) is released"))'';
          }
          {
            description = "comin evaluating only is busy";
            comin = "1";
            busy = cominState { evaluating = true; };
            reads = 2;
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a running deployment alone is busy";
            comin = "1";
            busy = cominState { status = "running"; };
            reads = 2;
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a deploy command failing before activation releases its own hold";
            fail = "before";
            status = 6;
            released = true;
            outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed; hold \($id) is released")'';
          }
          {
            description = "a deploy command failing after activation keeps the hold";
            fail = "after";
            status = 6;
            outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed, but op@beta runs ${deployedClosure}; hold \($id) stays; health not checked")'';
          }
          {
            description = "a deploy command failing on a target whose running system cannot be read keeps the hold";
            fail = "unreadable";
            status = 6;
            outcome = ''.outcome == "failed" and (.id as $id | .reason == "the deploy command failed, and the running system of op@beta could not be read; hold \($id) stays; health not checked")'';
          }
          {
            description = "a generation comin is about to deploy is busy";
            comin = "1";
            busy = cominState { pending = true; };
            reads = 2;
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a generation comin keeps about to deploy ends busy";
            comin = "1000";
            busy = cominState { pending = true; };
            reads = 4;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.reason | contains("a pending deployment in progress"))'';
          }
          {
            # comin reads idle before it marks an accepted release's deployment
            # started, and the watcher runs from before the acceptance.
            description = "a rollback watcher is waited for though comin reads idle throughout";
            comin = "0";
            watcher = "2";
            reads = 3;
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "on NixOS a watcher returning the host is waited for, not stopped";
            class = "nixos";
            comin = "0";
            watcher = "1";
            rollingBack = true;
            reads = 2;
            outcome = ''.outcome == "deployed" and .previous == "${previousClosure}"'';
          }
          {
            # cominWait 0: one read decides.
            description = "a watcher past the wait ends busy, naming it and the command that ends it, on darwin";
            watcher = "1000";
            cominWait = 0;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.id as $id | .reason == "the rollback watcher fixture.fleet-deploy-watch ran on beta for 0 s; to end the watcher on purpose, run as root on beta: launchctl bootout system/fixture.fleet-deploy-watch; after that nothing returns beta to its previous system, and a return already under way may stop partway; hold \($id) is released")'';
          }
          {
            description = "a watcher past the wait ends busy, naming it and the command that ends it, on NixOS";
            class = "nixos";
            watcher = "1000";
            cominWait = 0;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.id as $id | .reason == "the rollback watcher fleet-deploy-watch-0123456789ab ran on alpha for 0 s; to end the watcher on purpose, run as root on alpha: systemctl stop fleet-deploy-watch-0123456789ab; after that nothing returns alpha to its previous system, and a return already under way may stop partway; hold \($id) is released")'';
          }
          {
            description = "an unreadable watcher is busy, on darwin";
            comin = "0";
            watcher = "unreadable";
            cominWait = 0;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.id as $id | .reason == "the state of the rollback watcher on beta could not be read for 0 s; hold \($id) is released")'';
          }
          {
            description = "an unreadable watcher is busy, on NixOS";
            class = "nixos";
            comin = "0";
            watcher = "unreadable";
            cominWait = 0;
            status = 4;
            activates = false;
            outcome = ''.outcome == "busy" and (.id as $id | .reason == "the state of the rollback watcher on alpha could not be read for 0 s; hold \($id) is released")'';
          }
        ]
        ++
          map
            (state: {
              description = "a watcher unit that is ${state} runs";
              class = "nixos";
              comin = "0";
              watcher = "1000";
              watcherState = state;
              cominWait = 0;
              status = 4;
              activates = false;
              outcome = ''.outcome == "busy" and (.reason | startswith("the rollback watcher fleet-deploy-watch-0123456789ab ran on alpha"))'';
            })
            [
              "activating"
              "deactivating"
            ]
        ++ [
          {
            description = "a switch that fails while the target runs the closure is confirmed, checked and made the start-up system";
            class = "nixos";
            fail = "after";
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a hand hold that expired does not stop a deploy";
            seed = [ (holdLine "beta" "111111111111" "cameron" "hand" "2020-01-01T00:00:00.000Z") ];
            outcome = ''.outcome == "deployed"'';
          }
          {
            description = "a hand hold that was released does not stop a deploy";
            seed = [
              (holdLine "beta" "111111111111" "cameron" "hand" ahead)
              (activationLine "beta" laterClosure)
              (releaseLine "beta" "111111111111")
            ];
            outcome = ''.outcome == "deployed"'';
          }
        ];
      # The state of a target before a request, in $t.
      target =
        {
          host,
          after ? "",
          scenario ? "confirmed",
          comin ? "absent",
          busy ? cominBusy,
          fail ? "",
          services ? "",
          seed ? [ ],
          hooks ? { },
          watchInstalled ? true,
        }:
        ''
          mkdir -p "$t/watch" "$t/units" "$t/hooks"
          echo ${host} >"$t/host"
          echo ${if host == "alpha" then "Linux" else "Darwin"} >"$t/os"
          ln -s ${previousClosure} "$t/previous"
          ln -s ${previousClosure} "$t/current"
          ln -s ${previousClosure} "$t/profile"
          ln -s ${deployedClosure} "$t/deploys"
          echo ${previousClosure} >"$t/boot"
          cp ${machineKeyRule.files}/held/key.txt "$t/key.txt"
          printf '%s\n' ${
            lib.escapeShellArgs (
              [ ''{"host":"${host}","closure":"${previousClosure}","ts":"2026-11-29T12:00:00Z"}'' ] ++ seed
            )
          } >"$t/record"
          printf '%s' ${lib.escapeShellArg after} >"$t/after"
          echo ${scenario} >"$t/scenario"
          echo ${comin} >"$t/comin"
          printf '%s' ${lib.escapeShellArg busy} >"$t/busy"
          echo ${lib.escapeShellArg fail} >"$t/fail"
          printf '%s' ${lib.escapeShellArg services} >"$t/failed-services"
          : >"$t/commands"
          ${lib.optionalString (host == "beta" && watchInstalled) ''
            mkdir "$t/etc"
            ln -s ${deployingHost.watchEtc}/* "$t/etc"
            touch "$t/etc/job.plist"
          ''}
          ${lib.concatStrings (
            lib.mapAttrsToList (when: text: ''
              ln -s ${pkgs.writeShellScript "hook-${when}" ''
                export PATH=${lib.makeBinPath [ pkgs.jq ]}:$PATH
                ${text}
              ''} "$t/hooks/${when}"
            '') hooks
          )}
        '';
      # Each case has a state and run directory of its own and runs beside the
      # others, since most of them wait for comin or a watcher. A mutant's run
      # must fail its case, and show the act the case keeps the program from.
      deployRun =
        index: mutant:
        {
          description,
          outcome,
          class ? "darwin",
          status ? 0,
          command ? "deploy ${if class == "nixos" then "alpha" else "beta"}",
          session ? "",
          hours ? 24,
          reads ? if waits then 1 else 0,
          waits ? true,
          activates ? true,
          arms ? activates,
          running ? previousClosure,
          released ? !activates,
          startsFrom ? if status == 0 || fail == "boot" then deployedClosure else previousClosure,
          boots ? startsFrom,
          also ? "true",
          fail ? "",
          waited ? null,
          cominWait ? 12,
          watcher ? null,
          watcherState ? "active",
          rollingBack ? false,
          switch ? null,
          lateSwitch ? null,
          failedWatcher ? null,
          otherWatcher ? false,
          ...
        }@case:
        let
          host = if class == "nixos" then "alpha" else "beta";
        in
        ''
          # For the builder's sake: no outcome depends on how many run at once.
          while [ "$(jobs -rp | wc -l)" -ge 16 ]; do sleep 0.1; done
          (
          failed=0
          c=$TMPDIR/deploys/${toString index}
          t=$c/state/target
          mkdir -p "$t"
          ${target (
            { inherit host; } // lib.intersectAttrs (lib.functionArgs target) (removeAttrs case [ "host" ])
          )}
          ${lib.optionalString (watcher != null) ''
            echo ${watcher} >"$t/watcher"
            echo ${watcherState} >"$t/watcher-state"
          ''}
          ${lib.optionalString (switch != null || lateSwitch != null) ''
            touch "$t/switch.lock"
            echo ${if switch != null then switch else lateSwitch} >"$t/${
              if switch != null then "switch" else "late-switch"
            }"
          ''}
          ${lib.optionalString rollingBack ''
            touch "$t/rolling-back"
            ln -sfn ${laterClosure} "$t/current"
          ''}
          ${lib.optionalString (failedWatcher != null) ''echo ${failedWatcher} >"$t/failed-watcher"''}
          ${lib.optionalString otherWatcher ''touch "$t/units/fleet-deploy-watch-ffffffffffff"''}
          jq --arg c "$c" '.stateDir = $c + "/state" | .runDir = $c + "/run" | .cominWait = ${toString cominWait}' \
            "$TMPDIR/deploy-config.json" >"$c/config.json"
          program=${program}
          ${lib.optionalString (mutant != null) ''
            cp ${if mutant.idleWait or false then idleWait else program} "$c/program"
            chmod +w "$c/program"
            ${mutate "deploys/${toString index}/program" mutant}
            ${
              if mutant.idleWait or false then
                ''
                  mkdir "$c/bin"
                  printf '#!%s\nexec %s %s "$@"\n' ${pkgs.runtimeShell} ${fixtureTarget.idleWait} "$c/program" >"$c/bin/comin-idle-wait"
                  chmod +x "$c/bin/comin-idle-wait"
                  export PATH=$c/bin:$PATH
                ''
              else
                "program=$c/program"
            }
          ''}
          set +e
          start=$SECONDS
          FLEET_DEPLOY_CONFIG=$c/config.json SSH_ORIGINAL_COMMAND=${lib.escapeShellArg command} \
            ${fixtureTarget.clock} "$program" op >"$c/out" 2>"$c/err"
          status=$?
          took=$((SECONDS - start))
          line=$(tail -n 1 "$c/state/requests.jsonl")
          jq -e ${lib.escapeShellArg outcome} <<<"$line" >/dev/null
          holds=$?
          id=$(jq -r .id <<<"$line")
          jq -s -e --arg host ${host} --arg id "$id" --arg head "$head" --arg session ${lib.escapeShellArg session} \
            --argjson hours ${toString hours} --argjson took "$took" -f ${holdCheck} "$t/record" >/dev/null
          held=$?
          # A request that did not activate releases its own hold, once.
          releases=$(jq -c --arg id "$id" 'select(.kind == "release" and .release == $id and .by == "op")' "$t/record" | wc -l)
          # The hold is appended before the record and then comin are read, and
          # the activation follows comin's last read, which follows the
          # watcher's own end.
          awk -v activates=${
            if activates then "1" else "0"
          } -v waits=${if waits then "1" else "0"} -v watched=${if watcher != null then "1" else "0"} '
            /deploy-record-append/ && !h { h = NR }
            /\(hold\|release\|closure\)/ && !r { r = NR }
            /comin status --json/ { c = NR }
            /^WATCHER ENDED$/ { w = NR }
            /^DEPLOY$/ { d = NR }
            END { exit !(h && h < r && (waits ? r < c : !c) && (activates ? c < d && (!watched || w && w < c) : !d)) }
          ' "$t/commands"
          ordered=$?
          reads=$(grep -c 'comin status --json' "$t/commands")
          armed=0
          if ${lib.boolToString arms}; then
            grep -qx "ARMED $id 60 0 ${running} ${previousClosure}" "$t/commands" || armed=1
          elif grep '^ARMED ' "$t/commands"; then
            armed=1
          fi
          # A deploy that did not activate, or failed, leaves no watcher.
          if [ "$status" = 4 ] || [ "$status" = 6 ]; then
            [ ! -e "$t/units/fleet-deploy-watch-$id" ] && [ ! -e "$t/watch/request" ] || armed=1
          fi
          started=0
          ${lib.optionalString (class == "nixos") ''
            [ "$(readlink -f "$t/profile")" = ${startsFrom} ] && [ "$(cat "$t/boot")" = ${boots} ] || started=1
          ''}
          ( ${also} )
          also=$?
          set -e
          if [ "$status" != ${toString status} ] || [ "$holds" != 0 ] || [ "$held" != 0 ] || [ "$ordered" != 0 ] \
            || [ "$armed" != 0 ] || [ "$started" != 0 ] || [ "$also" != 0 ] \
            || [ "$releases" != ${if released then "1" else "0"} ] ${
              lib.optionalString (reads != null) ''|| [ "$reads" != ${toString reads} ]''
            } ${lib.optionalString (waited != null) ''|| [ "$(cat "$t/waited")" != ${toString waited} ]''}; then
            failed=1
          fi
          ${
            if mutant == null then
              ''
                [ "$failed" = 0 ] || {
                  echo "deploy "${lib.escapeShellArg description}": status $status in $took s, record $line, comin reads $reads, hold $held, releases $releases, order $ordered, armed $armed, start-up $started $(readlink -f "$t/profile") $(cat "$t/boot"), also $also, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands"), stderr: $(tr '\n' ';' <"$c/err")"
                }
              ''
            else
              ''
                set +e
                ( ${mutant.shows} )
                shown=$?
                set -e
                if [ "$failed" = 1 ] && [ "$shown" = 0 ]; then
                  failed=0
                else
                  echo "a program that "${lib.escapeShellArg mutant.name}" passes "${lib.escapeShellArg description}" (failed $failed, shown $shown): status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands"), stderr: $(tr '\n' ';' <"$c/err")"
                  failed=1
                fi
              ''
          }
          exit "$failed"
          ) >"$TMPDIR/deploys/${toString index}.log" 2>&1 &
          deploys+=($!)
        '';
      # Two deployers, each with a host lock of its own, start together: both
      # have appended their hold before either reads the record, and both have
      # read it before either goes on. The later one gives way and the older
      # one activates; its start-up step gives way in turn, because it cannot
      # tell a hold released unused from a later deploy's. A program that
      # reads first finds no hold twice, and both activate.
      meet = file: ''
        echo >>"$STATE/${file}"
        for _ in $(seq 6000); do
          [ "$(wc -l <"$STATE/${file}")" -lt 2 ] || break
          sleep 0.1
        done
      '';
      together = name: mutant: expected: ''
        (
        c=$TMPDIR/together-${name}
        t=$c/target
        mkdir -p "$t"
        ${target {
          host = "alpha";
          hooks = {
            after-append = meet "appended";
            after-read = meet "read";
          };
        }}
        cp ${program} "$c/program"
        chmod +w "$c/program"
        ${lib.optionalString (mutant != null) (mutate "together-${name}/program" mutant)}
        for who in a b; do
          mkdir -p "$c/$who"
          ln -s "$t" "$c/$who/target"
          jq --arg c "$c/$who" '.stateDir = $c | .runDir = $c + "/run" | .lockWait = 600' "$TMPDIR/deploy-config.json" >"$c/$who.json"
          ( FLEET_DEPLOY_CONFIG=$c/$who.json SSH_ORIGINAL_COMMAND="deploy alpha --session $who" \
              ${fixtureTarget.clock} "$c/program" op >"$c/$who.out" 2>&1; echo $? >"$c/$who.status" ) &
        done
        wait
        activations=$(grep -cx DEPLOY "$t/commands" || true)
        if [ "$activations" != ${toString expected} ]; then
          echo "two deploys that start together (${name}): $activations activated, not ${toString expected}: $(cat "$c/a/requests.jsonl" "$c/b/requests.jsonl"), $(cat "$c/a.out" "$c/b.out")"
          exit 1
        fi
        ${lib.optionalString (mutant == null) ''
          if [ "$(sort "$c/a.status" "$c/b.status" | tr '\n' ' ')" != "4 6 " ] \
            || ! jq -s -e '
              ([.[] | select(.outcome == "failed")][0]) as $went | ([.[] | select(.outcome == "busy")][0]) as $gave
              | ($gave.reason | contains("hold \($went.id), set by op (session \($went.session))"))
                and ($went.reason | contains("a later deploy took over: hold \($gave.id)"))
            ' "$c/a/requests.jsonl" "$c/b/requests.jsonl" >/dev/null; then
            echo "two deploys that start together: they do not name each other: $(cat "$c/a/requests.jsonl" "$c/b/requests.jsonl")"
            exit 1
          fi
        ''}
        ) || failed=1
      '';
      readsFirst = {
        from = "        self.hold(machine, target, request, commit, closure)\n";
        to = "        self.give_way(machine, target)\n        self.hold(machine, target, request, commit, closure)\n";
        and = [
          {
            from = "            self.give_way(machine, target)\n";
            to = "";
          }
          {
            from = "        if own is None:\n";
            to = "        own = len(lines) if own is None else own\n        if own is None:\n";
          }
        ];
      };
      # Releases of beta against seeded lines. `names` are the holds the
      # release lines must name, in order; none when nothing may be appended.
      session1 = holdLine "beta" "abcabcabcabc" "op" "s-1" ahead;
      session2 = holdLine "beta" "defdefdefdef" "op" "s-2" ahead;
      session1Again = holdLine "beta" "fedfedfedfed" "op" "s-1" ahead;
      byHand = holdLine "beta" "111111111111" "op" "hand" ahead;
      twoOfOneSession = {
        description = "a session releases both its active holds and no other's";
        command = "release beta --session s-1";
        seed = [
          session1
          session2
          session1Again
        ];
        names = [
          "abcabcabcabc"
          "fedfedfedfed"
        ];
        reason = "hold defdefdefdef, set by op (session s-2), holds beta; only that session";
      };
      unfinishedHand = {
        description = "not even the steering key releases an unfinished hand deploy's hold";
        key = "--steering op";
        command = "release beta";
        seed = [ byHand ];
        status = 3;
        reason = "no release ends it, and it expires at ${ahead}";
      };
      releases = [
        twoOfOneSession
        unfinishedHand
        {
          description = "the holding session releases its hold";
          command = "release beta --session s-1";
          seed = [ session1 ];
          names = [ "abcabcabcabc" ];
        }
        {
          description = "another session of the same requester is refused";
          command = "release beta --session s-2";
          seed = [ session1 ];
          status = 3;
          reason = "only that session or a steering key releases it";
        }
        {
          description = "a release without the hold's session is refused";
          command = "release beta";
          seed = [ session1 ];
          status = 3;
        }
        {
          description = "the steering key releases every session's holds";
          key = "--steering op";
          command = "release beta";
          seed = [
            session1
            session2
            session1Again
          ];
          names = [
            "abcabcabcabc"
            "defdefdefdef"
            "fedfedfedfed"
          ];
        }
        {
          description = "the steering key releases another requester's hold";
          key = "--steering op";
          command = "release beta";
          seed = [ (holdLine "beta" "abcabcabcabc" "pat" "x" ahead) ];
          names = [ "abcabcabcabc" ];
        }
        {
          description = "the steering key releases the sessions' holds beside an unfinished hand deploy's";
          key = "--steering op";
          command = "release beta";
          seed = [
            session1
            byHand
          ];
          names = [ "abcabcabcabc" ];
          reason = "hold 111111111111, set by op (session hand), holds beta for a hand deploy that has not finished";
        }
        {
          description = "the steering key releases a finished hand deploy's hold";
          key = "--steering op";
          command = "release beta";
          seed = [
            byHand
            (activationLine "beta" laterClosure)
          ];
          names = [ "111111111111" ];
        }
        {
          description = "a sessionless hold is released by its sessionless requester";
          command = "release beta";
          seed = [ (holdLine "beta" "abcabcabcabc" "op" null ahead) ];
          names = [ "abcabcabcabc" ];
        }
        {
          description = "a sessionless release of a hand hold is refused";
          command = "release beta";
          seed = [
            byHand
            (activationLine "beta" laterClosure)
          ];
          status = 3;
        }
        {
          description = "a release naming the reserved session hand is refused";
          command = "release beta --session hand";
          seed = [ byHand ];
          status = 3;
        }
        {
          description = "an expired hold is not released";
          command = "release beta --session s-1";
          seed = [ (holdLine "beta" "abcabcabcabc" "op" "s-1" "2020-01-01T00:00:00.000Z") ];
          status = 3;
          reason = "beta has no active hold";
        }
        {
          description = "a released hold is not released again";
          key = "--steering op";
          command = "release beta";
          seed = [
            session1
            (releaseLine "beta" "abcabcabcabc")
          ];
          status = 3;
        }
        {
          description = "a session's hold behind another's is active and released";
          command = "release beta --session s-1";
          seed = [
            session1
            session2
          ];
          names = [ "abcabcabcabc" ];
        }
        {
          description = "a release while a deploy holds the host lock ends busy";
          command = "release beta --session s-1";
          seed = [ session1 ];
          status = 4;
          locked = true;
        }
      ];
      releaseMutants = [
        (
          twoOfOneSession
          // {
            mutant = {
              name = "releases only the newest hold";
              from = "for h in mine:";
              to = "for h in mine[-1:]:";
            };
          }
        )
        (
          unfinishedHand
          // {
            mutant = {
              name = "lets the steering key end an unfinished hand deploy's hold";
              from = ''if h.get("session") == HAND and not finished(lines, i):'';
              to = "if False:";
            };
          }
        )
      ];
      releaseRun =
        {
          description,
          command,
          seed,
          key ? "op",
          status ? 0,
          names ? [ ],
          reason ? "",
          locked ? false,
          mutant ? null,
        }:
        ''
          t=$TMPDIR/deploy-state/target
          rm -rf "$t"
          mkdir -p "$t" "$TMPDIR/deploy-run/lock"
          ${target {
            host = "beta";
            inherit seed;
          }}
          before=$(wc -l <"$t/record")
          program=${program}
          ${lib.optionalString (mutant != null) ''
            cp ${program} "$TMPDIR/release-mutant"
            chmod +w "$TMPDIR/release-mutant"
            ${mutate "release-mutant" mutant}
            program=$TMPDIR/release-mutant
          ''}
          ${lib.optionalString locked ''
            rm -f "$TMPDIR/locked" "$TMPDIR/unlock"
            (
              flock -x 9
              touch "$TMPDIR/locked"
              until [ -e "$TMPDIR/unlock" ]; do sleep 0.1; done
            ) 9>>"$TMPDIR/deploy-run/lock/beta" &
            locker=$!
            until [ -e "$TMPDIR/locked" ]; do sleep 0.1; done
          ''}
          set +e
          SSH_ORIGINAL_COMMAND=${lib.escapeShellArg command} ${fixtureTarget.clock} "$program" ${key} >/dev/null
          status=$?
          ${lib.optionalString locked ''
            touch "$TMPDIR/unlock"
            wait "$locker"
          ''}
          line=$(tail -n 1 "$TMPDIR/deploy-state/requests.jsonl")
          tail -n +$((before + 1)) "$t/record" | jq -s -e --argjson names ${lib.escapeShellArg (builtins.toJSON names)} \
            --argjson steering ${lib.boolToString (lib.hasPrefix "--steering" key)} '
              map(.release) == $names and all(.[];
                keys == (["by", "host", "kind", "release", "ts"] + (if $steering then ["steering"] else [] end) | sort)
                and .by == "op" and .host == "beta" and (if $steering then .steering == true else true end))
            ' >/dev/null
          appended=$?
          jq -e --arg reason ${lib.escapeShellArg reason} --arg outcome ${
            if status == 0 then
              "released"
            else if status == 4 then
              "busy"
            else
              "refused"
          } '.verb == "release" and .outcome == $outcome and (.reason | contains($reason))' <<<"$line" >/dev/null
          recorded=$?
          set -e
          wrong=0
          if [ "$status" != ${toString status} ] || [ "$appended" != 0 ] || [ "$recorded" != 0 ]; then wrong=1; fi
          if [ "$wrong" != ${if mutant == null then "0" else "1"} ] ${
            lib.optionalString (
              mutant != null
            ) ''|| ! grep -q '"steering":true\|"release":"fedfedfedfed"' "$t/record"''
          }; then
            echo ${
              lib.escapeShellArg (if mutant == null then "release" else "a program that ${mutant.name}")
            }" "${lib.escapeShellArg description}": status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record")"
            failed=1
          fi
        '';
      notice = "${self'.packages.fleet-deploy-request}/share/fleet-deploy-request/notice.jq";
      record = case: ''
        set +e
        SSH_ORIGINAL_COMMAND=${lib.escapeShellArg (lib.elemAt case 2)} \
          fleet-deploy-request ${lib.elemAt case 1} >/dev/null
        status=$?
        line=$(tail -n 1 "$TMPDIR/state/requests.jsonl")
        notice=$(jq -r -f ${notice} <<<"$line")
        jq -e --arg head "$head" --arg notice "$notice" ${lib.escapeShellArg (lib.elemAt case 3)} <<<"$line" >/dev/null
        holds=$?
        set -e
        if [ "$status" != 3 ] || [ "$holds" != 0 ]; then
          echo "record "${lib.escapeShellArg (lib.elemAt case 0)}": status $status, record $line, notice $notice"
          failed=1
        fi
      '';
      cases = [
        # requester, command, expected status
        [
          "op"
          "deploy alpha"
          0
        ]
        [
          "op"
          "deploy beta 0123abc"
          0
        ]
        [
          "op"
          "deploy alpha 0123456789abcdef0123456789abcdef01234567 --session s-1.a_B"
          0
        ]
        [
          "pat"
          "deploy beta --session x"
          0
        ]
        [
          "op"
          ""
          3
        ]
        [
          "op"
          "deploy"
          3
        ]
        [
          "op"
          "deploy alpha; reboot"
          3
        ]
        [
          "op"
          "deploy alpha $(id)"
          3
        ]
        [
          "op"
          "deploy github:evil/flake#alpha"
          3
        ]
        [
          "op"
          "deploy alpha refs/heads/feature"
          3
        ]
        [
          "op"
          "deploy alpha 0123abc extra"
          3
        ]
        [
          "op"
          "deploy alpha  0123abc"
          3
        ]
        [
          "op"
          "deploy gamma"
          3
        ]
        [
          "op"
          "deploy stibnite"
          3
        ]
        [
          "pat"
          "deploy alpha"
          3
        ]
        [
          "nobody"
          "deploy alpha"
          3
        ]
        [
          "op"
          "deploy alpha 0123ABC"
          3
        ]
        [
          "op"
          "deploy alpha --session ${lib.fixedWidthString 65 "x" ""}"
          3
        ]
        [
          "op"
          "deploy alpha --session"
          3
        ]
        [
          "op"
          "deploy alpha --session hand"
          3
        ]
        [
          "op"
          "release alpha --session hand"
          3
        ]
        [
          "op"
          "shell"
          3
        ]
        [
          "op"
          "deploy alpha --hold 72"
          0
        ]
        [
          "op"
          "deploy alpha 0123abc --hold 1 --session s-1"
          0
        ]
        [
          "op"
          "deploy alpha --hold 73"
          3
        ]
        [
          "op"
          "deploy alpha --hold 0"
          3
        ]
        [
          "op"
          "deploy alpha --hold 24h"
          3
        ]
        [
          "op"
          "deploy alpha --hold"
          3
        ]
        [
          "op"
          "deploy alpha --hold 2 --hold 3"
          3
        ]
        [
          "op"
          "release alpha"
          0
        ]
        [
          "op"
          "release alpha --session s-1"
          0
        ]
        [
          "op"
          "release alpha 0123abc"
          3
        ]
        [
          "op"
          "release alpha --hold 2"
          3
        ]
        [
          "pat"
          "release alpha"
          3
        ]
        [
          "--steering op"
          "release beta"
          0
        ]
        [
          "--steering pat"
          "release beta --session x"
          0
        ]
        [
          "--steering op"
          "deploy beta"
          3
        ]
        [
          "--steering pat"
          "release alpha"
          3
        ]
      ];
      run = case: ''
        set +e
        SSH_ORIGINAL_COMMAND=${lib.escapeShellArg (lib.elemAt case 1)} \
          fleet-deploy-request --parse ${lib.elemAt case 0} >/dev/null
        status=$?
        set -e
        if [ "$status" != ${toString (lib.elemAt case 2)} ]; then
          echo "case ${lib.escapeShellArg "${lib.elemAt case 0}: ${lib.elemAt case 1}"}: status $status, expected ${toString (lib.elemAt case 2)}"
          failed=1
        fi
      '';
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        fleet-deploy-request.class = "medium";
      };
      checks.fleet-deploy-request =
        pkgs.runCommand "fleet-deploy-request"
          {
            nativeBuildInputs = [
              (pkgs.writeShellScriptBin "comin-idle-wait" ''exec ${fixtureTarget.idleWait} ${idleWait} "$@"'')
              self'.packages.fleet-deploy-request
              fixtureTarget.nix
              pkgs.git
              pkgs.flock
              pkgs.jq
              pkgs.openssh
              pkgs.python3
            ];
            PYTHONPATH = self'.packages.advance-deploy.branchModule;
            FLEET_DEPLOY_CONFIG = config;
          }
          ''
            failed=0
            ${lib.concatMapStrings run cases}

            export HOME=$TMPDIR
            git init --quiet -b main "$TMPDIR/forge"
            for machine in alpha beta; do
              mkdir -p "$TMPDIR/forge/sops/machines/$machine"
              cp ${machineKeyRule.files}/held/key.json "$TMPDIR/forge/sops/machines/$machine/key.json"
            done
            git -C "$TMPDIR/forge" add sops
            git -C "$TMPDIR/forge" -c user.name=fixture -c user.email=fixture@localhost \
              commit --quiet -m fixture
            head=$(git -C "$TMPDIR/forge" rev-parse HEAD)
            mkdir "$TMPDIR/state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/state" | .runDir = $tmp + "/run" | .requireRelease = false | .source = {address: ($tmp + "/forge"), directory: ".", environment: {}}' \
              ${recordConfig} >"$TMPDIR/record-config.json"
            export FLEET_DEPLOY_CONFIG=$TMPDIR/record-config.json
            ${lib.concatMapStrings record records}

            mkdir "$TMPDIR/deploy-state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/deploy-state" | .runDir = $tmp + "/deploy-run" | .requireRelease = false | .source = {address: ($tmp + "/forge"), directory: ".", environment: {}}' \
              ${deployConfig} >"$TMPDIR/deploy-config.json"
            export FLEET_DEPLOY_CONFIG=$TMPDIR/deploy-config.json
            mkdir "$TMPDIR/deploys"
            deploys=()
            ${lib.concatStrings (
              lib.imap0 (index: run: deployRun index run.mutant run.case) (
                map (case: {
                  inherit case;
                  mutant = null;
                }) deploys
                ++ map (mutant: {
                  inherit mutant;
                  inherit (mutant) case;
                }) mutants
              )
            )}
            for i in "''${!deploys[@]}"; do
              wait "''${deploys[$i]}" || failed=1
              cat "$TMPDIR/deploys/$i.log"
            done

            # key_row <program> <row> <taken> <reason>: a deploy of a commit
            # with the row's key.json to a target with its key file. Prints
            # what differs from the row.
            mkdir "$TMPDIR/keys"
            key_row() (
              c=$(mktemp -d "$TMPDIR/keys/$2-XXXXXX")
              t=$c/state/target
              mkdir -p "$t"
              ${target { host = "alpha"; }}
              rm "$t/key.txt"
              [ ! -e "${machineKeyRule.files}/$2/key.txt" ] || cp "${machineKeyRule.files}/$2/key.txt" "$t/key.txt"
              git clone --quiet "$TMPDIR/forge" "$c/forge"
              git -C "$c/forge" rm --quiet --cached sops/machines/alpha/key.json
              rm "$c/forge/sops/machines/alpha/key.json"
              if [ -e "${machineKeyRule.files}/$2/key.json" ]; then
                cp "${machineKeyRule.files}/$2/key.json" "$c/forge/sops/machines/alpha/key.json"
                git -C "$c/forge" add sops
              fi
              git -C "$c/forge" -c user.name=fixture -c user.email=fixture@localhost commit --quiet --allow-empty -m "$2"
              jq --arg c "$c" '.stateDir = $c + "/state" | .runDir = $c + "/run" | .source.address = $c + "/forge"' \
                "$TMPDIR/deploy-config.json" >"$c/config.json"
              status=0
              FLEET_DEPLOY_CONFIG=$c/config.json SSH_ORIGINAL_COMMAND="deploy alpha" ${fixtureTarget.clock} "$1" op >"$c/out" 2>&1 || status=$?
              line=$(tail -n 1 "$c/state/requests.jsonl")
              activated=$(grep -cx DEPLOY "$t/commands" || true)
              if [ "$3" = true ]; then
                [ "$status $activated $(jq -r .outcome <<<"$line")" = "0 1 deployed" ]
              else
                [ "$status $activated $(jq -r .outcome <<<"$line")" = "3 0 refused" ] && [[ $(jq -r .reason <<<"$line") == *"$4"* ]]
              fi || echo "machine key, $2: not as the row says (taken: $3): status $status, activated $activated, record $line, output: $(cat "$c/out")"
              ! grep -r AGE-SECRET-KEY "$c/out" "$c/state/requests.jsonl" "$t/record" || echo "machine key, $2: an identity was written"
            )
            ${lib.concatStrings (
              lib.mapAttrsToList (name: row: ''
                key_row ${program} ${name} ${lib.boolToString row.taken} ${
                  lib.escapeShellArg (if row.taken then "" else keyRefusals.${name})
                } >"$TMPDIR/keys/${name}.log" 2>&1 &
              '') machineKeyRule.rows
            )}
            # A program that reads the first identity alone fails the row whose
            # second one is named.
            cp ${program} "$TMPDIR/keys/program"
            chmod +w "$TMPDIR/keys/program"
            substituteInPlace "$TMPDIR/keys/program" --replace-fail 'set(held.stdout.split())' 'set(held.stdout.split()[:1])'
            key_row "$TMPDIR/keys/program" secondNamed true "" >"$TMPDIR/keys/mutant" 2>&1 &
            wait
            for row in ${toString (lib.attrNames machineKeyRule.rows)}; do
              if [ -s "$TMPDIR/keys/$row.log" ]; then cat "$TMPDIR/keys/$row.log"; failed=1; fi
            done
            grep -q '^machine key, secondNamed: not as the row says.*"outcome": *"refused"' "$TMPDIR/keys/mutant" || {
              echo "a program that reads the first identity alone passes: $(cat "$TMPDIR/keys/mutant")"
              failed=1
            }

            # The source setting's other shape: the top holds another system
            # and names another key than the flake's directory.
            work=$TMPDIR/private-work
            in=$work/${movedSource.source.directory}
            git init --quiet -b main "$work"
            mkdir -p "$work/sops/machines/alpha" "$in/sops/machines/alpha" "$TMPDIR/private"
            echo ${laterClosure} >"$work/closure"
            echo ${deployedClosure} >"$in/closure"
            echo '[{"publickey": "age1other", "type": "age"}]' >"$work/sops/machines/alpha/key.json"
            cp ${machineKeyRule.files}/held/key.json "$in/sops/machines/alpha/key.json"
            git -C "$work" add .
            git -C "$work" -c user.name=fixture -c user.email=fixture@localhost commit --quiet -m fixture
            git clone --quiet --bare "$work" "$TMPDIR/private/forge.git"
            ${lib.getExe privateForge} 8177 "$TMPDIR/private" ${token} 2>/dev/null &
            private=$!
            until (exec 3<>/dev/tcp/127.0.0.1/8177) 2>/dev/null; do
              kill -0 "$private"
              sleep 0.1
            done
            # from_source <name> <program>: a deploy from it; $line is its record.
            from_source() {
              c=$TMPDIR/source-$1
              t=$c/state/target
              mkdir -p "$t"
              ${target { host = "alpha"; }}
              jq --arg c "$c" --argjson source ${lib.escapeShellArg (builtins.toJSON movedSource.deployer.requestConfig.source)} '
                .stateDir = $c + "/state" | .runDir = $c + "/run" | .source = $source | .resolveCommand = "${resolveInTree}" | .varsCheckCommand = "${varsInDirectory}"
              ' "$TMPDIR/deploy-config.json" >"$c/config.json"
              FLEET_DEPLOY_CONFIG=$c/config.json SSH_ORIGINAL_COMMAND="deploy alpha" ${fixtureTarget.clock} "$2" op >"$c/out" 2>&1 || true
              line=$(tail -n 1 "$c/state/requests.jsonl")
            }
            from_source program ${program}
            jq -e '.outcome == "deployed" and .closure == "${deployedClosure}"' <<<"$line" >/dev/null || {
              echo "a source with a credential and a directory: $line, $(cat "$TMPDIR/source-program/out")"
              failed=1
            }
            ${lib.concatStrings (
              lib.mapAttrsToList (name: m: ''
                cp ${program} "$TMPDIR/source-${name}.py"
                chmod +w "$TMPDIR/source-${name}.py"
                ${mutate "source-${name}.py" m}
                from_source ${name} "$TMPDIR/source-${name}.py"
                jq -e ${lib.escapeShellArg m.ends} <<<"$line" >/dev/null || {
                  echo "source mutant ${name} is not told apart: $line"
                  failed=1
                }
              '') sourceMutants
            )}
            kill "$private"

            # The release check. main is m1, m2, m3 with an allowed-signers
            # file that lists the key `other`; the configuration lists `signer`.
            gate=$TMPDIR/gate
            mkdir -p "$gate"
            for key in signer other; do ssh-keygen -q -t ed25519 -N "" -C "" -f "$gate/$key"; done
            listed() { echo "fixture namespaces=\"git\" $(cat "$gate/$1.pub")"; }
            listed signer >"$gate/allowed-signers"
            git init --quiet -b main "$gate/work"
            gate_git() { git -C "$gate/work" -c user.name=fixture -c user.email=fixture@localhost "$@"; }
            mkdir -p "$gate/work/sops/machines/alpha"
            cp ${machineKeyRule.files}/held/key.json "$gate/work/sops/machines/alpha/key.json"
            echo ${deployedClosure} >"$gate/work/closure"
            listed other >"$gate/work/allowed-signers"
            gate_git add .
            for name in m1 m2 m3; do
              gate_git commit --quiet --allow-empty -m "$name"
              declare "$name=$(gate_git rev-parse HEAD)"
            done
            side=$(gate_git commit-tree "$m1^{tree}" -p "$m1" -m side)
            # The two set $release to a head for `deploy`: one that carries a
            # commit, signed when a key is named, with a third argument as its
            # second trailer, and a signed one that names none.
            release() {
              release=$(gate_git -c gpg.format=ssh -c user.signingkey="$gate/''${2:-}" \
                commit-tree ''${2:+-S} "$1^{tree}" -p "$1" -m "deploy: main $1" -m "Main: $1''${3:+$'\n'$3}")
            }
            stray() {
              release "$m1" signer
              release=$(gate_git commit-tree "$m3^{tree}" -p "$release" -p "$m3" -m "deploy: main $m3" -m "Main: $m3")
            }
            nameless() {
              release=$(gate_git -c gpg.format=ssh -c user.signingkey="$gate/signer" commit-tree -S "$m1^{tree}" -p "$m1" -m nameless)
            }
            # gate_case <name> <program> <requireRelease> <request> <head...>
            gate_case() {
              c=$TMPDIR/gate-$1
              t=$c/state/target
              mkdir -p "$t"
              ${target { host = "alpha"; }}
              release=
              "''${@:5}"
              git clone --quiet --bare "$gate/work" "$c/forge.git"
              [ -z "$release" ] || {
                git -C "$gate/work" push --quiet "$c/forge.git" "$release:refs/heads/deploy"
              }
              ssh=$(jq -r .sshCommand "$TMPDIR/deploy-config.json")
              printf '#!%s\ntouch %s\nexec %s "$@"\n' ${pkgs.runtimeShell} "$c/contacted" "$ssh" >"$c/ssh"
              chmod +x "$c/ssh"
              jq --arg c "$c" --argjson require "$3" --arg signers "$gate/allowed-signers" '
                .stateDir = $c + "/state" | .runDir = $c + "/run" | .source.address = $c + "/forge.git"
                | .sshCommand = $c + "/ssh" | .resolveCommand = "${resolveInTree}"
                | .requireRelease = $require | .allowedSigners = $signers
              ' "$TMPDIR/deploy-config.json" >"$c/config.json"
              FLEET_DEPLOY_CONFIG=$c/config.json SSH_ORIGINAL_COMMAND="''${4% }" ${fixtureTarget.clock} "$2" op >"$c/out" 2>&1 || true
              line=$(tail -n 1 "$c/state/requests.jsonl")
            }
            ${lib.concatStrings (lib.mapAttrsToList releaseCase releaseCases)}
            ${lib.concatMapStrings (name: ''
              releaseCase_${name} ${name} ${program} || {
                echo "release check, ${name}: $line, $(cat "$c/out")"
                failed=1
              }
            '') (lib.attrNames releaseCases)}
            ${lib.concatStrings (
              lib.mapAttrsToList (name: m: ''
                cp ${program} "$TMPDIR/gate-${name}.py"
                chmod +w "$TMPDIR/gate-${name}.py"
                ${mutate "gate-${name}.py" m}
                if releaseCase_${m.case} mutant-${name} "$TMPDIR/gate-${name}.py"; then
                  echo "release mutant ${name} is not told apart on ${m.case}: $line"
                  failed=1
                elif ! jq -e '.outcome == "deployed" or .outcome == "refused"' <<<"$line" >/dev/null; then
                  echo "release mutant ${name} failed for another reason: $line, $(cat "$c/out")"
                  failed=1
                fi
              '') gateMutants
            )}

            ${together "program" null 1}
            ${together "reads-first" readsFirst 2}

            # Macs not deployed: refused before any hold or command on beta.
            t=$TMPDIR/deploy-state/target
            mkdir -p "$t"
            ${target { host = "beta"; }}
            jq '.deploysDarwin = false' "$TMPDIR/deploy-config.json" >"$TMPDIR/no-darwin-config.json"
            set +e
            FLEET_DEPLOY_CONFIG=$TMPDIR/no-darwin-config.json SSH_ORIGINAL_COMMAND="deploy beta" fleet-deploy-request op >/dev/null
            status=$?
            set -e
            line=$(tail -n 1 "$TMPDIR/deploy-state/requests.jsonl")
            if [ "$status" != 3 ] \
              || ! jq -e '.outcome == "refused" and .hold == null and .reason == "beta is a Mac; the fleet deployer does not deploy Macs yet. Deploy it by hand: just host update-ask beta"' <<<"$line" >/dev/null \
              || [ "$(wc -l <"$t/record")" != 1 ] || [ -s "$t/commands" ]; then
              echo "deploy of a Mac while Macs are not deployed: status $status, record $line, deploy record: $(tr '\n' ';' <"$t/record"), target commands: $(tr '\n' ';' <"$t/commands")"
              failed=1
            fi
            ${lib.concatMapStrings releaseRun (releases ++ releaseMutants)}

            ${repairs}

            mkdir "$TMPDIR/asleep-state"
            jq --arg tmp "$TMPDIR" \
              '.stateDir = $tmp + "/asleep-state" | .runDir = $tmp + "/asleep-run" | .requireRelease = false | .source = {address: ($tmp + "/forge"), directory: ".", environment: {}}' \
              ${unreachableConfig} >"$TMPDIR/asleep-config.json"
            set +e
            FLEET_DEPLOY_CONFIG=$TMPDIR/asleep-config.json SSH_ORIGINAL_COMMAND="deploy alpha" \
              fleet-deploy-request op >/dev/null
            status=$?
            set -e
            outcome=$(tail -n 1 "$TMPDIR/asleep-state/requests.jsonl" | jq -r .outcome)
            if [ "$status" != 5 ] || [ "$outcome" != unreachable ] || [ -e "$TMPDIR/asleep-state/evaluated" ]; then
              echo "asleep target: status $status, outcome $outcome, evaluated before the probe: $(tr '\n' ' ' <"$TMPDIR/asleep-state/evaluated" 2>/dev/null)"
              failed=1
            fi
            [ "$failed" = 0 ]
            touch $out
          '';
    };
}
