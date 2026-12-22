# Tern roles per host, flake.lib.tern.hosts, keyed by name so a machine
# without a configuration here can hold one. A fingerprint is recorded only
# as read on the host's console or a pinned SSH session; null until then.
{ config, lib, ... }:
let
  inherit (lib) types;
in
{
  options.flake.fleet.tern.hosts = lib.mkOption {
    type = types.attrsOf (
      types.submodule {
        options = {
          viewer = lib.mkOption {
            type = types.bool;
            description = "Whether the host runs Tern's window; its primary account's home then takes the tern aspect.";
          };
          sessionHost = lib.mkOption {
            type = types.nullOr (
              types.submodule {
                options = {
                  fingerprint = lib.mkOption {
                    type = types.nullOr (types.strMatching "SHA256:[A-Za-z0-9+/]{43}");
                    description = "The host's Tern host-key fingerprint, or null until read out of band.";
                  };
                  account = lib.mkOption {
                    type = types.str;
                    description = "The account the host's sessions run as.";
                  };
                  reachesRoot = lib.mkOption {
                    type = types.bool;
                    description = "Whether a session, and so every key that may attach, reaches root on the host.";
                  };
                };
              }
            );
            description = "Null, or the host's session-host record.";
          };
        };
      }
    );
    description = "Each host's Tern roles, keyed by host name.";
  };

  config.flake.fleet.tern.hosts = {
    pyrite = {
      viewer = true;
      sessionHost = {
        fingerprint = "SHA256:S2R7SRZc0c7+cJZIWOjl/Yc1gb6xRszd/2qkEfxq80U";
        account = "cameron";
        reachesRoot = true;
      };
    };
    # On a Mac nothing compares reachesRoot with the configuration; here it is
    # true by the primary user's sudo rule in modules/darwin/base-essentials.nix.
    stibnite = {
      viewer = true;
      sessionHost = {
        fingerprint = "SHA256:pMBXSG0a2ZXlNfR/uEVsGwsANMJeO530vZ83wsJwrm0";
        account = "crs58";
        reachesRoot = true;
      };
    };
  };

  config.flake.lib.tern = {
    inherit (config.flake.fleet.tern) hosts;

    # The keys file of every session host: the person's attach keys.
    attachKeysFile =
      pkgs:
      let
        inherit (config.flake.users.crs58.meta) attachKeys;
      in
      pkgs.writeText "tern-attach-keys" (
        lib.concatMapStrings (line: "${line}\n") (
          lib.optional (attachKeys.app != null) attachKeys.app ++ attachKeys.phones
        )
      );

    # The bodies of the keys a person's meta holds both to attach and to log
    # in with. sshd's record and alert see only logins, so a shared key would
    # hide which door it was used at.
    sharedAttachKeys =
      meta:
      let
        # The option type of both fields (loginKeyLine, modules/home/users/lib.nix)
        # starts at the key type and refuses a line with options.
        body = line: lib.elemAt (lib.splitString " " line) 1;
      in
      lib.intersectLists (map body meta.sshKeys) (
        map body (lib.optional (meta.attachKeys.app != null) meta.attachKeys.app ++ meta.attachKeys.phones)
      );
  };
}
