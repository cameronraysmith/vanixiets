# checks.x86_64-linux.tern judges the viewer aspect on a standalone home with
# a stub osConfig. Mutants that break its rules must be rejected by message.
# Among the rules:
# - fish only on a session host;
# - the two widths app-owned;
# - Zed as the external editor where the home has it, by the full path of what
#   the host installs, and no editor elsewhere;
# - the package and its desktop entry on a Linux viewer only, the entry with
#   the package's icon and the name of Tern's window;
# - the session agent on a Mac that is a viewer and a session host, and nowhere
#   else;
# - that agent under the label and command Tern looks for, listening on the
#   mesh address alone, without a relay;
# - that agent with its keys file in the store and the declared state
#   directory;
# - nothing delivered where viewer is false or no record exists.
#
# The comparisons run in the builder.
{
  self,
  inputs,
  lib,
  ...
}:
{
  perSystem =
    {
      pkgs,
      system,
      ...
    }:
    let
      # Written out, so that the package and the entry cannot agree on another.
      appId = "so.stencil.tern";
      widths = [
        "file_tree.width"
        "git.inspector_width"
      ];
      sessionHost = {
        fingerprint = null;
        acceptsLoginKey = false;
      };
      records = {
        session-viewer = {
          viewer = true;
          inherit sessionHost;
        };
        viewer = {
          viewer = true;
          sessionHost = null;
        };
        session-only = {
          viewer = false;
          inherit sessionHost;
        };
      };
      home =
        {
          hostName,
          isDarwin ? false,
          own ? { },
        }:
        (inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = import inputs.nixpkgs {
            system = if isDarwin then "aarch64-darwin" else "x86_64-linux";
            overlays = [ self.overlays.default ];
          };
          extraSpecialArgs.osConfig = if hostName == null then null else { networking.hostName = hostName; };
          modules = [
            self.modules.homeManager.tern
            {
              home = {
                username = "fixture";
                homeDirectory = if isDarwin then "/Users/fixture" else "/home/fixture";
                stateVersion = "25.05";
              };
              _module.args.flake.lib.tern.hosts = records;
            }
            own
          ];
        }).config;
      isTern = p: (p.pname or null) == "stencil-tern";
      # The aspect's rules for a record, independent of how the module
      # writes them.
      rules =
        record: isDarwin: h:
        let
          viewer = record != null && record.viewer;
          session = record != null && record.sessionHost != null;
          entry = h.managedConfigs.tern or null;
          zed = h.programs.zed-editor;
          editor =
            if zed.enable && isDarwin then
              lib.getExe self.packages.aarch64-darwin.zeditor
            else if zed.enable && zed.package != null then
              "${zed.package}/bin/zeditor"
            else
              null;
          launch = viewer && !isDarwin;
          desktop = h.xdg.desktopEntries.Tern or null;
          installed = lib.any isTern h.home.packages;
          exe = lib.getExe (lib.findFirst isTern pkgs.hello h.home.packages);
          where = if isDarwin then "on darwin" else "where viewer is false";
          agent = h.vanixiets.tern.sessionAgent;
          serves = viewer && session && isDarwin;
          words = agent.ProgramArguments;
          after =
            flag:
            lib.elemAt (words ++ [ null ]) (
              1 + lib.lists.findFirstIndex (w: w == flag) (lib.length words - 1) words
            );
        in
        lib.optional (!viewer && entry != null) "managedConfigs.tern is delivered where viewer is false"
        ++ lib.optional (viewer && entry == null) "a viewer has no managedConfigs.tern"
        ++ lib.optionals (viewer && entry != null) (
          lib.optional ((entry.settings.shell or null) != (if session then "fish" else null))
            "shell is ${
              builtins.toJSON (entry.settings.shell or null)
            } on a host whose sessionHost is ${builtins.toJSON session}"
          ++ lib.optional (entry.appOwned != widths) "appOwned is ${builtins.toJSON entry.appOwned}"
          ++
            lib.optional ((entry.settings.git.external_editor or null) != editor)
              "the external editor is ${builtins.toJSON (entry.settings.git.external_editor or null)}"
        )
        ++ lib.optional (launch && desktop == null) "a Linux viewer has no Tern desktop entry"
        ++ lib.optional (launch && !installed) "a Linux viewer lacks the Tern package"
        ++ lib.optional (
          launch && installed && desktop != null && desktop.exec != exe
        ) "the Tern desktop entry runs another program than the installed package"
        ++ lib.optional (
          launch && desktop != null && desktop.icon != appId
        ) "the Tern desktop entry does not name Tern's icon"
        ++ lib.optional (
          launch && desktop != null && (desktop.settings.StartupWMClass or null) != appId
        ) "the Tern desktop entry does not name Tern's window"
        ++ lib.optional (!launch && desktop != null) "a Tern desktop entry is delivered ${where}"
        ++ lib.optional (!launch && installed) "the Tern package is delivered ${where}"
        ++
          lib.optional (serves != (agent != null))
            "the session agent is ${if agent == null then "missing" else "delivered"}"
        ++ lib.optionals (serves && agent != null) (
          lib.optional (
            agent.Label != "so.stencil.tern.remote"
            ||
              lib.take 4 words != [
                "/Applications/Tern.app/Contents/MacOS/tern"
                "remote"
                "serve"
                "--user"
              ]
          ) "Tern does not find its service in the agent"
          ++ lib.optional (
            after "--listen" != "[${self.lib.mesh.addressOf self.lib.mesh.instance "session-viewer"}]:8376"
          ) "the agent does not listen on the mesh address alone"
          ++ lib.optional (after "--relay" != "none") "the agent uses a relay"
          ++ lib.optional (
            !lib.hasPrefix builtins.storeDir (toString (after "--authorized-keys"))
          ) "the agent's keys file is not in the store"
          ++ lib.optional (
            after "--state-dir" != h.vanixiets.tern.stateDir
          ) "the agent has another state directory"
        );
      homeCase =
        args: want:
        let
          record = if args.hostName == null then null else records.${args.hostName} or null;
        in
        {
          got = rules record (args.isDarwin or false) (home args);
          inherit want;
        };
      homeCases = {
        session-viewer = homeCase { hostName = "session-viewer"; } [ ];
        viewer-darwin = homeCase {
          hostName = "viewer";
          isDarwin = true;
        } [ ];
        session-darwin = homeCase {
          hostName = "session-viewer";
          isDarwin = true;
        } [ ];
        zed-darwin = homeCase {
          hostName = "viewer";
          isDarwin = true;
          own.programs.zed-editor = {
            enable = true;
            package = null;
          };
        } [ ];
        zed-linux = homeCase {
          hostName = "viewer";
          own.programs.zed-editor.enable = true;
        } [ ];
        zed-without-package = homeCase {
          hostName = "viewer";
          own.programs.zed-editor = {
            enable = true;
            package = null;
          };
        } [ ];
        mutant-editor-from-path = homeCase {
          hostName = "viewer";
          own.programs.zed-editor.enable = true;
          own.managedConfigs.tern.settings.git.external_editor = lib.mkForce "zeditor";
        } [ "the external editor is \"zeditor\"" ];
        mutant-agent-relayed =
          homeCase
            {
              hostName = "session-viewer";
              isDarwin = true;
              own.vanixiets.tern.sessionAgent = lib.mkForce {
                Label = "so.stencil.tern.remote";
                ProgramArguments = [
                  "/bin/sh"
                  "-c"
                  "exec tern remote serve --user"
                ];
              };
            }
            [
              "Tern does not find its service in the agent"
              "the agent does not listen on the mesh address alone"
              "the agent uses a relay"
              "the agent's keys file is not in the store"
              "the agent has another state directory"
            ];
        session-only = homeCase { hostName = "session-only"; } [ ];
        no-record = homeCase { hostName = "elsewhere"; } [ ];
        no-osConfig = homeCase { hostName = null; } [ ];
        mutant-shell-on-viewer = homeCase {
          hostName = "viewer";
          isDarwin = true;
          own.managedConfigs.tern.settings.shell = "fish";
        } [ "shell is \"fish\" on a host whose sessionHost is false" ];
        mutant-width-dropped = homeCase {
          hostName = "session-viewer";
          own.managedConfigs.tern.appOwned = lib.mkForce [ "file_tree.width" ];
        } [ "appOwned is [\"file_tree.width\"]" ];
        mutant-delivered-without-viewer = homeCase {
          hostName = "session-only";
          own.managedConfigs.tern = {
            format = "json";
            target = "/home/fixture/settings.json";
            settings = { };
          };
        } [ "managedConfigs.tern is delivered where viewer is false" ];
        mutant-desktop-entry-without-viewer = homeCase {
          hostName = "session-only";
          own.xdg.desktopEntries.Tern = {
            name = "Tern";
            exec = "tern";
          };
        } [ "a Tern desktop entry is delivered where viewer is false" ];
        mutant-package-dropped = homeCase {
          hostName = "session-viewer";
          own.home.packages = lib.mkForce [ ];
        } [ "a Linux viewer lacks the Tern package" ];
        mutant-other-program = homeCase {
          hostName = "session-viewer";
          own.xdg.desktopEntries.Tern.exec = lib.mkForce "/bin/false";
        } [ "the Tern desktop entry runs another program than the installed package" ];
        mutant-icon-dropped = homeCase {
          hostName = "session-viewer";
          own.xdg.desktopEntries.Tern.icon = lib.mkForce null;
        } [ "the Tern desktop entry does not name Tern's icon" ];
        mutant-window-dropped = homeCase {
          hostName = "session-viewer";
          own.xdg.desktopEntries.Tern.settings = lib.mkForce { };
        } [ "the Tern desktop entry does not name Tern's window" ];
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        tern.class = "small";
        tern-load-agent = {
          class = "medium";
          measured = false;
        };
      };
      # The activation step that loads a Mac's agent, run against a launchctl
      # that keeps its loaded job in a file, in every way it can go wrong.
      checks.tern-load-agent =
        let
          words = [
            "/bin/tern"
            "--keys"
            "/new key file"
          ];
          launchctl = pkgs.writeShellScript "launchctl" ''
            case "$1 $MODE" in
              print*)
                [ -e "$HOME/job" ] || exit 113
                printf 'job = {\n\targuments = {\n'
                sed 's/^/\t\t/' "$HOME/job"
                printf '\t}\n\n\tpid = 1\n}\n'
                ;;
              "bootout stuck") exit 0 ;;
              "bootout noisy") rm "$HOME/job"; exit 36 ;;
              bootout*) echo bootout >> "$HOME/calls"; rm "$HOME/job" ;;
              "bootstrap refused") exit 5 ;;
              "bootstrap stale") echo /bin/tern > "$HOME/job" ;;
              bootstrap*) echo "bootstrap $2" >> "$HOME/calls"; printf '%s\n' ${lib.escapeShellArgs words} > "$HOME/job" ;;
            esac
          '';
          source = pkgs.writeText "agent.plist" "new";
          step = pkgs.writeShellScript "step" (
            "set -eu -o pipefail\n"
            + self.lib.ternLoadAgent {
              label = "fixture";
              inherit source words launchctl;
            }
          );
        in
        pkgs.runCommand "tern-load-agent" { } ''
          fail() { echo "tern-load-agent: $1" >&2; exit 1; }
          # start MODE JOB FILE: a home whose launchd runs JOB and whose agent file holds FILE.
          start() {
            export MODE="$1" HOME="$PWD/$RANDOM$RANDOM"
            mkdir -p "$HOME/Library/LaunchAgents"
            [ -z "$2" ] || printf '%s\n' "$2" > "$HOME/job"
            [ -z "$3" ] || printf %s "$3" > "$HOME/Library/LaunchAgents/fixture.plist"
          }
          file() { cat "$HOME/Library/LaunchAgents/fixture.plist"; }
          current=$(printf '%s\n' ${lib.escapeShellArgs words})

          start plain /old old
          ${step} || fail "a replacement fails"
          [ "$(cat "$HOME/job")" = "$current" ] && [ "$(file)" = new ] || fail "a replacement leaves the old job or file"
          grep -qx "bootstrap user/$(id -u)" "$HOME/calls" || fail "the job is not loaded in the background domain"
          ${step} && [ "$(wc -l < "$HOME/calls")" = 2 ] || fail "a current job is replaced again"

          start plain "" ""
          ${step} && [ "$(cat "$HOME/job")" = "$current" ] || fail "a first load fails"

          start plain /old new
          ${step} && [ "$(cat "$HOME/job")" = "$current" ] || fail "an old job beside a current file is left running"

          start noisy /old old
          ${step} && [ "$(cat "$HOME/job")" = "$current" ] || fail "a bootout that ends the job and exits 36 stops the step"

          sed 's/sleep 0.5/:/' ${step} > quick; chmod +x quick
          start stuck /old old
          if ./quick 2> err; then fail "a job that does not go is reported as replaced"; fi
          [ "$(file)" = old ] && grep -q "fixture still runs with its old arguments" err || fail "a stuck job: $(cat err)"

          start refused /old old
          if ${step} 2> err; then fail "a refused load is reported as done"; fi
          grep -q "no service runs" err && grep -q "launchctl bootstrap user/" err || fail "a refused load: $(cat err)"

          start stale /old old
          if ${step} 2> err; then fail "a job loaded with other arguments is reported as done"; fi
          grep -q "other arguments" err || fail "a stale load: $(cat err)"

          start plain /old old
          DRY_RUN=1 ${step} > out && [ "$(cat "$HOME/job")" = /old ] || fail "a dry run changes the job"
          touch "$out"
        '';
      checks.tern =
        pkgs.runCommand "tern"
          {
            nativeBuildInputs = [ pkgs.jq ];
            cases = builtins.toJSON { inherit homeCases; };
            passAsFile = [ "cases" ];
          }
          ''
            set -euo pipefail
            jq -e '(.homeCases | length) == 19' "$casesPath" > /dev/null \
              || { echo "tern: expected 19 home cases" >&2; exit 1; }
            wrong=$(jq -r '
              to_entries[] | .key as $set | .value | to_entries[]
              | select(.value.got != .value.want)
              | "\($set).\(.key): got \(.value.got | tojson), want \(.value.want | tojson)"' "$casesPath")
            if [ -n "$wrong" ]; then
              echo "tern: wrong cases:" >&2
              echo "$wrong" >&2
              exit 1
            fi
            for size in 48 128 512; do
              icon=${self.packages.${system}.stencil-tern}/share/icons/hicolor/''${size}x$size/apps/${appId}.png
              [ -s "$icon" ] || { echo "tern: the package has no icon $icon" >&2; exit 1; }
            done
            touch "$out"
          '';
    };
}
