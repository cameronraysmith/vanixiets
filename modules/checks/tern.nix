# checks.x86_64-linux.tern judges the Tern feature's rules, each with mutants
# that must be rejected by message: the ternInNoPackageList judge over literal
# hosts, one per class and package list; the viewer aspect on a standalone
# home with a stub osConfig (fish only on a session host, the two widths
# app-owned, the profile's desktop entry and PATH entry on a Linux viewer
# only, nothing delivered where viewer is false or no record exists);
# and tern-install's derivation naming no Tern derivation. The comparisons run
# in the builder.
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
      self',
      system,
      ...
    }:
    let
      ternPackage = self'.packages.stencil-tern;

      judge = self.lib.tern.packageListFailures;
      message =
        where:
        "fixture: ${where} holds stencil-tern, a closed-beta build no closure nixbot builds may hold";
      host = class: lists: {
        nixpkgs.hostPlatform.system = if class == "darwin" then "aarch64-darwin" else "x86_64-linux";
        environment.systemPackages = lists.system or [ ];
        users.users.fixture.packages = lists.user or [ ];
        home-manager.users.fixture.home.packages = lists.home or [ ];
      };
      listWhere = {
        system = "environment.systemPackages";
        user = "users.users.fixture.packages";
        home = "home-manager.users.fixture.home.packages";
      };
      packageCases = {
        clean = {
          got = judge "fixture" (host "nixos" { });
          want = [ ];
        };
        nixpkgsTern = {
          got = judge "fixture" (
            host "nixos" {
              system = [
                {
                  pname = "tern";
                  version = "2.4.3";
                }
              ];
            }
          );
          want = [ ];
        };
      }
      // lib.listToAttrs (
        lib.concatMap
          (
            class:
            lib.mapAttrsToList (
              list: where:
              lib.nameValuePair "${class}-${list}" {
                got = judge "fixture" (host class { ${list} = [ (ternPackage.overrideAttrs (_: { })) ]; });
                want = [ (message where) ];
              }
            ) listWhere
          )
          [
            "nixos"
            "darwin"
          ]
      );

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
      profileBin = "/nix/var/nix/profiles/tern/bin";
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
          onPath = lib.elem profileBin h.home.sessionPath;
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
        ++ lib.optional (
          launch && desktop != null && desktop.exec != "${profileBin}/tern"
        ) "the Tern desktop entry runs ${builtins.toJSON desktop.exec}"
        ++ lib.optional (
          launch && desktop != null && (desktop.settings.TryExec or null) != "${profileBin}/tern"
        ) "the Tern desktop entry's TryExec is ${builtins.toJSON (desktop.settings.TryExec or null)}"
        ++ lib.optional (launch && !onPath) "a Linux viewer lacks ${profileBin} on sessionPath"
        ++ lib.optional (!launch && desktop != null) "a Tern desktop entry is delivered ${where}"
        ++ lib.optional (!launch && onPath) "${profileBin} is on sessionPath ${where}";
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
            exec = "${profileBin}/tern";
          };
        } [ "a Tern desktop entry is delivered where viewer is false" ];
      };

      # The derivations a derivation's attributes name directly: runtimeInputs
      # reach tern-install's script text, so a Tern among them appears here.
      ternDrvs = map (d: builtins.unsafeDiscardStringContext d.drvPath) [
        ternPackage
        ternPackage.src
      ];
      contextOf =
        v:
        if builtins.isString v then
          lib.attrNames (builtins.getContext v)
        else if builtins.isList v then
          lib.concatMap contextOf v
        else
          [ ];
      ternInputs =
        drv: lib.filter (p: lib.elem p ternDrvs) (lib.concatMap contextOf (lib.attrValues drv.drvAttrs));
      installCases = {
        tern-install = {
          got = ternInputs self'.packages.tern-install;
          want = [ ];
        };
        mutant-runtime-input = {
          got = ternInputs (self'.packages.tern-install.override { openssh = ternPackage; });
          want = [ (builtins.unsafeDiscardStringContext ternPackage.drvPath) ];
        };
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.tern = {
        class = "medium";
        measured = false;
      };
      checks.tern =
        pkgs.runCommand "tern"
          {
            nativeBuildInputs = [ pkgs.jq ];
            cases = builtins.toJSON {
              inherit packageCases homeCases installCases;
            };
            passAsFile = [ "cases" ];
          }
          ''
            set -euo pipefail
            jq -e '(.packageCases | length) == 8 and (.homeCases | length) == 9 and (.installCases | length) == 2' "$casesPath" > /dev/null \
              || { echo "tern: expected 8 package, 9 home and 2 install cases" >&2; exit 1; }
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
