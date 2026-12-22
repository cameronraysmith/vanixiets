# checks.x86_64-linux.tern judges the viewer aspect on a standalone home with
# a stub osConfig, with mutants that must be rejected by message: fish only on
# a session host, the two widths app-owned, the package and its desktop entry
# on a Linux viewer only, nothing delivered where viewer is false or no record
# exists. The comparisons run in the builder.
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
      widths = [
        "file_tree.width"
        "git.inspector_width"
      ];
      sessionHost.fingerprint = null;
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
          launch = viewer && !isDarwin;
          desktop = h.xdg.desktopEntries.Tern or null;
          installed = lib.any isTern h.home.packages;
          exe = lib.getExe (lib.findFirst isTern pkgs.hello h.home.packages);
          where = if isDarwin then "on darwin" else "where viewer is false";
        in
        lib.optional (!viewer && entry != null) "managedConfigs.tern is delivered where viewer is false"
        ++ lib.optional (viewer && entry == null) "a viewer has no managedConfigs.tern"
        ++ lib.optionals (viewer && entry != null) (
          lib.optional ((entry.settings.shell or null) != (if session then "fish" else null))
            "shell is ${
              builtins.toJSON (entry.settings.shell or null)
            } on a host whose sessionHost is ${builtins.toJSON session}"
          ++ lib.optional (entry.appOwned != widths) "appOwned is ${builtins.toJSON entry.appOwned}"
        )
        ++ lib.optional (launch && desktop == null) "a Linux viewer has no Tern desktop entry"
        ++ lib.optional (launch && !installed) "a Linux viewer lacks the Tern package"
        ++ lib.optional (
          launch && installed && desktop != null && desktop.exec != exe
        ) "the Tern desktop entry runs another program than the installed package"
        ++ lib.optional (!launch && desktop != null) "a Tern desktop entry is delivered ${where}"
        ++ lib.optional (!launch && installed) "the Tern package is delivered ${where}";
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
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.tern.class = "small";
      checks.tern =
        pkgs.runCommand "tern"
          {
            nativeBuildInputs = [ pkgs.jq ];
            cases = builtins.toJSON { inherit homeCases; };
            passAsFile = [ "cases" ];
          }
          ''
            set -euo pipefail
            jq -e '(.homeCases | length) == 11' "$casesPath" > /dev/null \
              || { echo "tern: expected 11 home cases" >&2; exit 1; }
            wrong=$(jq -r '
              to_entries[] | .key as $set | .value | to_entries[]
              | select(.value.got != .value.want)
              | "\($set).\(.key): got \(.value.got | tojson), want \(.value.want | tojson)"' "$casesPath")
            if [ -n "$wrong" ]; then
              echo "tern: wrong cases:" >&2
              echo "$wrong" >&2
              exit 1
            fi
            touch "$out"
          '';
    };
}
