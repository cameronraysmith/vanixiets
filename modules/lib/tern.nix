# Tern roles per host, flake.lib.tern.hosts, keyed by name so a machine
# without a configuration here can hold one. A fingerprint is recorded only
# as read on the host's console or a pinned SSH session; null until then.
{ config, lib, ... }:
let
  inherit (lib) types;
  inherit (config.flake.users.crs58) meta;
  inherit (config.flake.lib.tern) attachLinesOf keyBody;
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
                  acceptsLoginKey = lib.mkOption {
                    type = types.bool;
                    default = false;
                    description = "Whether the person's login key may attach beside their phones' attach keys. Only for a host whose sshd accepts that key for this account, so that attaching reaches nothing a login does not.";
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
        acceptsLoginKey = true;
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
        acceptsLoginKey = true;
      };
    };
  };

  config.flake.lib.tern = {
    inherit (config.flake.fleet.tern) hosts;

    # The keys that may attach to a host, from the person's meta and the
    # host's sessionHost record. The login key comes from loginKeys, as sshd's
    # does, so replacing it there replaces it here.
    attachLinesOf =
      meta: sessionHost:
      lib.optional (sessionHost.acceptsLoginKey && meta.loginKeys.current != null) meta.loginKeys.current
      ++ meta.attachKeys.phones;

    attachKeysFile =
      pkgs: host:
      pkgs.writeText "tern-attach-keys" (
        lib.concatMapStrings (line: "${line}\n") (
          attachLinesOf meta config.flake.fleet.tern.hosts.${host}.sessionHost
        )
      );

    # { host; account; line; } for each key declared to attach to a collecting
    # NixOS session host, the set TernAttachWithUndeclaredKey reads. A Mac's
    # attaches are not collected.
    attachEnvelope = lib.concatLists (
      lib.mapAttrsToList (
        host: record:
        lib.optionals
          (
            record.sessionHost != null
            && lib.elem host config.flake.lib.loginEnvelopeObligations.collectingHosts
          )
          (
            map (line: {
              inherit host line;
              inherit (record.sessionHost) account;
            }) (attachLinesOf meta record.sessionHost)
          )
      ) config.flake.fleet.tern.hosts
    );

    # loginKeyLine (modules/home/users/lib.nix), the type of login and attach
    # keys, starts at the key type and refuses a line with options.
    keyBody = line: lib.elemAt (lib.splitString " " line) 1;

    # The bodies of the keys a person's meta declares for attaching alone and
    # also holds as login keys: such a key would open sshd, and root, from a
    # phone's Tern app.
    sharedAttachKeys =
      meta: lib.intersectLists (map keyBody meta.sshKeys) (map keyBody meta.attachKeys.phones);
  };
}
