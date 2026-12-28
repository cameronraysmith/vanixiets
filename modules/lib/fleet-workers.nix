# The Omnigent worker relation: flake.fleet.workers.<owner> declares, once,
# the hosts that run a person's Omnigent worker, the worker account's uid on
# each NixOS host and the owner's Linear labels.
# Generated from it:
# - the omnigent clan instance's host settings
#   (clan/inventory/services/omnigent.nix);
# - the fleet deployer's requesters (lib/fleet-deployer.nix);
# - each NixOS host's worker accounts and groups
#   (clan/inventory/services/users/omnigent-workers.nix);
# - through flake.lib.workerAccountsOn, the worker accounts among each host's
#   shared-reference-tree participants.
#
# A uid is an allocation already on the host's disk, so it is written here
# rather than derived.
# expectedOwners (lib/omnigent-fleet-obligations.nix), hostMatrix and
# serverMatrix (checks/omnigent-workers.nix) and omnigent-acp-spawn-env's host
# list stay literal: they are what the generated inventory is judged against.
{ config, lib, ... }:
let
  inherit (lib) types;
  flakeConfig = config;
in
{
  options.flake.fleet.workers = lib.mkOption {
    type = types.attrsOf (
      types.submodule (
        { name, ... }:
        let
          owner = name;
        in
        {
          options = {
            linearLabels = lib.mkOption {
              type = types.listOf types.str;
              description = "The Linear workspaces the owner's worker holds an API key for.";
            };
            hosts = lib.mkOption {
              type = types.attrsOf (
                types.submodule (
                  { name, ... }:
                  {
                    options.containers = lib.mkOption {
                      type = types.attrs;
                      default = { };
                      description = "The worker's container settings on this host; omitted from the inventory when empty.";
                    };
                    # Required on a NixOS host, where it is read when the
                    # worker account is generated.
                    options.uid = lib.mkOption {
                      type = types.nullOr types.ints.positive;
                      default = null;
                      apply =
                        uid:
                        assert lib.assertMsg (uid != null || flakeConfig.flake.lib.hosts.${name}.class != "nixos")
                          "flake.fleet.workers.${owner}.hosts.${name}.uid: a worker on a NixOS host pins its account's uid from the host's /var/lib/nixos/uid-map, or a free uid before the account is first created";
                        uid;
                      description = "The worker account's uid on this host; rootless container access names the account's user manager and runtime directory by it.";
                    };
                  }
                )
              );
              description = "The hosts that run the owner's worker.";
            };
          };
        }
      )
    );
    apply =
      workers:
      let
        unknown = lib.filter (owner: !(flakeConfig.flake.users ? ${owner})) (lib.attrNames workers);
      in
      assert lib.assertMsg (
        unknown == [ ]
      ) "flake.fleet.workers: ${lib.concatStringsSep ", " unknown} is not a flake.users key";
      workers;
    description = "Omnigent worker owners (flake.users keys) and the hosts that run their workers.";
  };

  config.flake.fleet.workers = {
    cameron = {
      linearLabels = [
        "personal"
        "work"
      ];
      hosts = {
        magnetite = {
          uid = 1003;
          containers.engine = "rootless-podman";
        };
        pyrite = {
          uid = 1002;
          containers = {
            engine = "rootless-podman";
            incus = "restricted";
          };
        };
        stibnite = { };
      };
    };
    janettesmith = {
      linearLabels = [ "personal" ];
      hosts = {
        magnetite = {
          uid = 1004;
          containers.engine = "rootless-podman";
        };
        pyrite = {
          uid = 1003;
          containers = {
            engine = "rootless-podman";
            incus = "restricted";
          };
        };
      };
    };
  };

  # The sorted worker account names (omnigent-<owner>) on a host.
  config.flake.lib.workerAccountsOn =
    host:
    map (owner: "omnigent-${owner}") (
      lib.attrNames (lib.filterAttrs (_: worker: worker.hosts ? ${host}) config.flake.fleet.workers)
    );
}
