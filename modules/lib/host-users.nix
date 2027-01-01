# Host-user attachments: flake.fleet.hosts.<host>.users.<account>, one record
# per account a person holds on a host, declared here once for every host.
# The option merges into lib/hosts.nix's host submodule. From these records
# are generated:
# - the clan user instances' machine lists (hostsOfAccount);
# - each host's primaryUser (lib/hosts.nix);
# - nix-darwin's admin account and the darwin uids, the secret bridge and the
#   homes (system/home-manager-integration.nix);
# - the home checks' user lists (checks/home.nix);
# - the omnigraph-access client role
#   (clan/inventory/services/omnigraph-access.nix);
# - a machine's API key for totum, and the home's configuration that names it
#   (system/totum-key.nix).
#
# Omnigent worker accounts have no attachment: they belong to the worker
# relation (lib/fleet-workers.nix) and the omnigent-host modules.
#
# A field that contradicts the host's class, or an account that is not a
# flake.users key, throws when it is read, naming the field, as the
# registry's other class constraints do.
{ config, lib, ... }:
let
  inherit (lib) types;
  flakeConfig = config;
  homeModules = config.flake.modules.homeManager;

  hostUsersModule =
    { name, config, ... }:
    let
      host = config;
      where = "flake.fleet.hosts.${name}.users";
      attachmentModule =
        { name, ... }:
        let
          at = "${where}.${name}";
        in
        {
          options = {
            primary = lib.mkOption {
              type = types.bool;
              default = false;
              description = "Whether this account is the person the host belongs to.";
            };
            admin = lib.mkOption {
              type = types.bool;
              default = false;
              apply =
                v:
                assert lib.assertMsg (!v || host.class == "darwin")
                  "${at}.admin: true on a ${host.class} host; only a darwin host has an admin attachment (NixOS administration is the clan user instance's groups)";
                v;
              description = "Whether this account is nix-darwin's admin account (system.primaryUser).";
            };
            sopsBridge = lib.mkOption {
              type = types.bool;
              default = host.class == "nixos";
              defaultText = lib.literalExpression ''class == "nixos"'';
              apply =
                v:
                assert lib.assertMsg (!v || host.class == "nixos")
                  "${at}.sopsBridge: true on a ${host.class} host, which has no age-key bridge (the darwin hm-sops-bridge module sets only the secrets view)";
                v;
              description = "Whether the person's personal age key is bridged to the account (hm-sops-bridge).";
            };
            uid = lib.mkOption {
              type = types.nullOr types.ints.positive;
              default = null;
              apply =
                v:
                assert lib.assertMsg (
                  (v != null) == (host.class == "darwin")
                ) "${at}.uid: ${builtins.toJSON v} does not fit a ${host.class} host (darwin a uid, nixos null)";
                v;
              description = "The account's uid on a darwin host; null on NixOS, where clan allocates it.";
            };
            shellAndKeysFromUserService = lib.mkOption {
              type = types.bool;
              default = false;
              description = "Whether the account's clan user service sets its login shell and SSH authorized keys (modules/clan/inventory/services/users/cameron.nix does), so the host modules must not set them. A fact about the account: every attachment of one account states the same value (flake.lib.shellAndKeysFromUserService).";
            };
            omnigraphClient = lib.mkOption {
              type = types.bool;
              default = false;
              description = "Whether this account's home reaches the person's omnigraph server with the person's token: the host is then a client of the omnigraph-access instance whose person holds the account (flake.lib.omnigraphAccess.problems fails a mark that no instance's person holds).";
            };
            totumKey = lib.mkOption {
              type = types.bool;
              default = false;
              description = "Whether the host makes an API key of its own for the web app totum, which this account owns and the agents running in it use (system/totum-key.nix). The mark takes effect only on the release that contains it and the key: from then on the home's totum/config.json names the key under \"default\", and `totum key set` refuses that name. totum accepts the key only once its fingerprint is entered on its page Keys. At most one attachment per host has the mark.";
            };
            zenBrowser = lib.mkOption {
              type = types.nullOr (
                types.submodule {
                  options.profilePath = lib.mkOption {
                    type = types.strMatching "[^/]+";
                    description = "The profile directory under the browser's profiles root.";
                  };
                }
              );
              default = null;
              # A phone's tags is null, so null is tested before membership.
              apply =
                v:
                assert lib.assertMsg (v == null || (host.tags != null && lib.elem "workstation" host.tags))
                  "${at}.zenBrowser: set on a host whose tags (${builtins.toJSON host.tags}) are null or lack \"workstation\"";
                v;
              description = "The Zen profile directory this pair adopts or creates; non-null selects the parts flake.attachmentFieldParts.zenBrowser names. On darwin it is the directory Zen's installs.ini selects.";
            };
            rootKey = lib.mkOption {
              type = types.nullOr (
                types.submodule {
                  options.serial = lib.mkOption {
                    type = types.ints.positive;
                    description = "The YubiKey's serial number, as `ykman list --serials` prints it.";
                  };
                }
              );
              default = null;
              apply =
                v:
                assert lib.assertMsg (v == null || (host.tags != null && lib.elem "workstation" host.tags))
                  "${at}.rootKey: set on a host whose tags (${builtins.toJSON host.tags}) are null or lack \"workstation\"";
                v;
              description = "The YubiKey holding one of the root secrets identities, which lives at this host and is used from this account; non-null selects the parts flake.attachmentFieldParts.rootKey names. At most one attachment per host has one, and each serial is held once in the fleet.";
            };
            extraImports = lib.mkOption {
              # raw, not deferredModule: a deferredModule list wraps each
              # module in a fresh one, losing its key, so a module also
              # imported by the person's aggregates would apply twice and
              # reorder the home's lists.
              type = types.listOf types.raw;
              default = [ ];
              description = "Home modules this pair imports beyond the person's own.";
            };
            overrides = lib.mkOption {
              type = types.deferredModule;
              default = { };
              description = "A home-manager module for this pair; it may take osConfig and pkgs.";
            };
          };
        };
    in
    {
      options.users = lib.mkOption {
        type = types.attrsOf (types.submodule attachmentModule);
        default = { };
        apply =
          users:
          let
            names = lib.attrNames users;
            unknown = lib.filter (n: !(flakeConfig.flake.users ? ${n})) names;
            admins = lib.filter (n: users.${n}.admin) names;
            rootKeys = lib.filter (n: users.${n}.rootKey != null) names;
            totumKeys = lib.filter (n: users.${n}.totumKey) names;
          in
          assert lib.assertMsg (
            unknown == [ ]
          ) "${where}: ${lib.concatStringsSep ", " unknown} is not a flake.users key";
          assert lib.assertMsg (host.class != "darwin" || lib.length admins == 1)
            "${where}: a darwin host has exactly one attachment with admin = true, found ${toString (lib.length admins)} (${lib.concatStringsSep ", " admins})";
          assert lib.assertMsg (lib.length rootKeys <= 1)
            "${where}: at most one attachment per host has a rootKey, found ${toString (lib.length rootKeys)} (${lib.concatStringsSep ", " rootKeys})";
          assert lib.assertMsg (lib.length totumKeys <= 1)
            "${where}: at most one attachment per host has totumKey, found ${toString (lib.length totumKeys)} (${lib.concatStringsSep ", " totumKeys})";
          users;
        description = "The accounts people hold on the host, keyed by account name (a flake.users key).";
      };
    };
in
{
  options.flake.fleet.hosts = lib.mkOption {
    type = types.attrsOf (types.submodule hostUsersModule);
    # Fleet-wide, so it cannot live in an attachment's apply, which would
    # read its own value.
    apply =
      hosts:
      let
        holders = lib.concatLists (
          lib.mapAttrsToList (
            host: h:
            lib.mapAttrsToList (account: a: {
              inherit (a.rootKey) serial;
              at = "${host}.users.${account}";
            }) (lib.filterAttrs (_: a: a.rootKey != null) h.users)
          ) hosts
        );
        bySerial = lib.groupBy (x: toString x.serial) holders;
        repeated = lib.filterAttrs (_: xs: lib.length xs > 1) bySerial;
      in
      assert lib.assertMsg (repeated == { })
        "flake.fleet.hosts: rootKey serial ${
          lib.concatStringsSep "; " (
            lib.mapAttrsToList (s: xs: "${s} is held by ${lib.concatMapStringsSep ", " (x: x.at) xs}") repeated
          )
        }; each YubiKey lives at one workstation";
      hosts;
  };

  config.flake.fleet.hosts = {
    cinnabar.users.cameron.shellAndKeysFromUserService = true;
    electrum.users.cameron.shellAndKeysFromUserService = true;
    galena.users.cameron.shellAndKeysFromUserService = true;
    scheelite.users.cameron.shellAndKeysFromUserService = true;
    magnetite.users.cameron = {
      shellAndKeysFromUserService = true;
      omnigraphClient = true;
    };
    pyrite.users.cameron = {
      primary = true;
      shellAndKeysFromUserService = true;
      omnigraphClient = true;
      extraImports = with homeModules; [
        niri
        dms
        bitwarden-key-pins
        linux-workstation
        night-light
      ];
      rootKey.serial = 32720759;
      zenBrowser.profilePath = "v390cpau.Default Profile";
      overrides =
        {
          config,
          lib,
          osConfig,
          ...
        }:
        {
          # Validate with the exact derivation installed by nixpkgs' NixOS module.
          programs.niri.package = osConfig.programs.niri.package;
          # Bitwarden is left out: its own "start automatically" setting writes
          # ~/.config/autostart/bitwarden.desktop, which starts it into the tray.
          programs.niri.startupWorkspaces = [
            {
              workspace = "term";
              appId = "org.wezfurlong.wezterm";
              command = lib.getExe' config.programs.wezterm.package "wezterm";
            }
            {
              workspace = "web";
              appId = "zen-beta";
              command = lib.getExe' config.programs.zen-browser.finalPackage "zen-beta";
            }
            {
              workspace = "code";
              appId = "dev.zed.Zed";
              command = lib.getExe' config.programs.zed-editor.package "zeditor";
            }
          ];
          # The omnigraph desktop client, on a workstation used at a display.
          programs.omnigraph.studio.enable = true;
          vanixiets.awsCredentials.enable = true;
        };
    };
    stibnite.users.crs58 = {
      primary = true;
      admin = true;
      uid = 501;
      omnigraphClient = true;
      totumKey = true;
      rootKey.serial = 32720546;
      zenBrowser.profilePath = "3vrjsd9j.Default (release)";
      extraImports = [
        homeModules.bitwarden-key-pins
        homeModules.live-voice
        homeModules.transcribe-audio
      ];
      overrides =
        { pkgs, lib, ... }:
        {
          home.packages = [
            pkgs.aeneas
            (lib.hiPrio pkgs.charon)
          ];
          # Incus k3s profiles (see ADR-004): instance profiles for k3s
          # clusters in Colima.
          incus.k3sProfiles.k3s-dev.ip = "192.100.0.10";
          programs.omnigraph.studio.enable = true;
          vanixiets.awsCredentials.enable = true;
          vanixiets.ternCarly = {
            enable = true;
            repository = "projects/personal-system";
          };
        };
    };
    # blackphos is a reserved name with no machine; these attachments are the
    # template for the next MacBook. raquel is to be deployed while she has no
    # screen session there, so her home may run no gui-domain launchd agent.
    blackphos.users = {
      crs58 = {
        admin = true;
        uid = 502;
      };
      raquel = {
        primary = true;
        uid = 506;
        overrides.deploysWithoutScreenSession = true;
      };
    };
    # All three laptop accounts are deployed while they have no screen session
    # on the laptop, so none may run a gui-domain launchd agent.
    argentum.users = {
      christophersmith = {
        primary = true;
        uid = 501;
        overrides.deploysWithoutScreenSession = true;
        zenBrowser.profilePath = "aqmuri6r.Default (release)";
      };
      cameron = {
        admin = true;
        uid = 502;
        shellAndKeysFromUserService = true;
        omnigraphClient = true;
        overrides.deploysWithoutScreenSession = true;
        zenBrowser.profilePath = "iflrkznj.Default (release)";
      };
      raquel = {
        uid = 503;
        overrides.deploysWithoutScreenSession = true;
        zenBrowser.profilePath = "uhlvva1j.Default (release)";
      };
    };
    rosegold.users = {
      janettesmith = {
        primary = true;
        uid = 501;
        overrides.deploysWithoutScreenSession = true;
        zenBrowser.profilePath = "l94ijiyf.Default (release)";
      };
      cameron = {
        admin = true;
        uid = 502;
        shellAndKeysFromUserService = true;
        omnigraphClient = true;
        overrides.deploysWithoutScreenSession = true;
        zenBrowser.profilePath = "4b0q10wb.Default (release)";
      };
    };
  };

  # The sorted names of the hosts with an attachment for `account`.
  config.flake.lib.hostsOfAccount =
    account:
    lib.attrNames (lib.filterAttrs (_: host: host.users ? ${account}) config.flake.fleet.hosts);

  # Whether `account`'s clan user service sets its login shell and SSH
  # authorized keys, read from its attachments. The fact is the account's, so
  # every attachment of the account must state the same value; reading it
  # fails, naming the hosts on each side, when they disagree.
  config.flake.lib.shellAndKeysFromUserService =
    account:
    let
      byValue = lib.partition (
        host: config.flake.fleet.hosts.${host}.users.${account}.shellAndKeysFromUserService
      ) (config.flake.lib.hostsOfAccount account);
    in
    assert lib.assertMsg (byValue.right == [ ] || byValue.wrong == [ ])
      "flake.fleet.hosts.<host>.users.${account}.shellAndKeysFromUserService: the attachments of ${account} disagree: true on ${lib.concatStringsSep ", " byValue.right}, false on ${lib.concatStringsSep ", " byValue.wrong}";
    byValue.right != [ ];
}
