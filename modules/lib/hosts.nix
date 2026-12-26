# Fleet host registry: flake.fleet.hosts holds one typed record per fleet
# member, the only place a member's name, system or overlay address is
# written. `class`, `fqdn`, `address`, `targetHost`, `memoryGiB`, `enrolled`,
# `cloud` and `primaryUser` are read-only fields the submodule derives from the
# name, the declared fields, the committed flake source,
# flake.lib.cloudMachines and the host's user attachments (lib/host-users.nix);
# `zerotier` carries today's ZeroTier address and member id, or null for a
# host that is no member, until ZeroTier is retired. Whether a host is
# enrolled and whether its cloud server is up are
# independent facts; `machineCheck` may be "evaluate" only while the server
# is down. A field that contradicts the host's class or cloud state throws
# when it is read, so flake.lib.nixEvalJobsBoundProblems' tryEval still
# catches it. flake.lib.hosts is the read-only alias every reader uses.
{
  config,
  lib,
  self,
  ...
}:
let
  inherit (config.flake.lib)
    fleet
    mesh
    cloudMachines
    cloudMachineMemoryGiB
    ;
  inherit (lib) types;
  flakeConfig = config;

  # Each cloud machine's provider, machine type and whether its server
  # exists, read from the terraform table, which stays their only writer.
  # A row must name its machine type: it decides the server's price, memory
  # and boot mode, so it has no default.
  cloudRecords = lib.concatMapAttrs (
    provider: machines:
    lib.mapAttrs (name: m: {
      inherit provider;
      type =
        m.serverType or m.machineType
          or (throw "flake.fleet.hosts.${name}.cloud.type: flake.lib.cloudMachines.${provider}.${name} sets neither serverType nor machineType");
      inherit (m) enabled;
    }) machines
  ) cloudMachines;

  # A deploy target's toplevel must have been built in CI, so "evaluate" is
  # accepted only on a cloud host whose server is down. null when the value
  # is accepted, otherwise the message that names the host.
  machineCheckProblem =
    name: cloud: v:
    if v == "build" || (cloud != null && !cloud.enabled) then
      null
    else
      "flake.fleet.hosts.${name}.machineCheck: \"evaluate\" on a host whose server exists (a host with no cloud server, or cloud.enabled); its machine check must build its toplevel";

  # tincapp, the phones' C tinc client, cannot take the post-quantum key
  # exchange, so a phone keeps "default". null when the value is accepted,
  # otherwise the message that names the host.
  meshCryptoProblem =
    name: class: v:
    if v == "default" || class != "android" then
      null
    else
      "flake.fleet.hosts.${name}.meshCrypto: a phone's host file never carries the key-exchange lines, so a phone keeps \"default\"";

  hostModule =
    { name, config, ... }:
    let
      where = "flake.fleet.hosts.${name}";
    in
    {
      options = {
        system = lib.mkOption {
          type = types.nullOr (
            types.enum [
              "x86_64-linux"
              "aarch64-linux"
              "aarch64-darwin"
            ]
          );
          description = "The host's Nix system; null for a member that runs no Nix configuration (a phone).";
        };
        endpoints = lib.mkOption {
          type = types.listOf types.str;
          description = "Public names the host is dialled at.";
        };
        publicIPv4 = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The host's own public IPv4 address, also the A record of its endpoint, or null for a host without one. `just host repair` dials it, so that it needs neither the private network nor a name.";
        };
        publicIPv6 = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          description = "The host's own public IPv6 address, or null where nothing needs it. The web-reach probe asks each `mesh` web service over it.";
        };
        meshCrypto = lib.mkOption {
          type = types.enum [
            "default"
            "pq"
          ];
          default = if config.class == "android" then "default" else mesh.crypto;
          apply =
            v:
            let
              problem = meshCryptoProblem name config.class v;
            in
            if problem == null then v else throw problem;
          description = "The host's tincr `crypto` setting (clan/services/tincr): `pq` writes the post-quantum key exchange into its host file on every peer. Defaults to `flake.lib.mesh.crypto`, and to `default` on a phone, which cannot be set to `pq`. A host and its peers must run commits on the same side of a change to this value, because a pair whose host files disagree does not fall back to the classical exchange and does not connect; after its switch a host is never activated from, or rolled back to, a commit older than the switch.";
        };
        deployUser = lib.mkOption {
          type = types.nullOr types.str;
          description = "The account clan deploys the host as; null for a member that is never deployed.";
        };
        services = lib.mkOption {
          type = types.listOf types.str;
          description = "Service labels the host has, published under the fleet domain at its address unless parked; readers take them from `flake.lib.publishedServices`.";
        };
        tags = lib.mkOption {
          type = types.nullOr (types.listOf types.str);
          default = null;
          apply =
            v:
            assert lib.assertMsg (
              (v == null) == (config.class == "android")
            ) "${where}.tags: a host that runs Nix states its tags, a phone none";
            v;
          description = "The clan inventory tags of a host that runs Nix; clan services select machines by them. null for a phone.";
        };
        description = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          apply =
            v:
            assert lib.assertMsg (
              (v == null) == (config.class == "android")
            ) "${where}.description: a host that runs Nix states its description, a phone none";
            v;
          description = "The clan inventory description of a host that runs Nix. null for a phone.";
        };
        zerotier = lib.mkOption {
          type = types.nullOr (
            types.submodule {
              options = {
                address = lib.mkOption {
                  type = types.str;
                  description = "The host's ZeroTier address.";
                };
                memberId = lib.mkOption {
                  type = types.str;
                  description = "The host's ZeroTier member id.";
                };
              };
            }
          );
          default = null;
          description = "The host's ZeroTier address and member id; null, the default, for a host that is no ZeroTier member, such as a reserved name with no machine.";
        };
        # The person a machine belongs to, if it is anyone's: the one
        # attachment with primary = true (lib/host-users.nix), or null for a
        # shared server or a phone. flake.lib.fleetDeployer derives who may
        # deploy a machine from it, and its obligation requires the user to
        # have an account on that machine.
        primaryUser = lib.mkOption {
          readOnly = true;
          type = types.nullOr (types.enum (lib.attrNames flakeConfig.flake.users));
          description = "The person the host belongs to, derived from its attachments: a name under flake.users, or null.";
        };
        sshClientVersion = lib.mkOption {
          type = types.nullOr types.str;
          default = null;
          apply =
            v:
            assert lib.assertMsg (
              v == null || config.class == "darwin"
            ) "${where}.sshClientVersion: set on a ${config.class} host; only a Mac records it";
            v;
          description = ''
            The version of a Mac's /usr/bin/ssh as `/usr/bin/ssh -V` prints it
            on that Mac (for example "10.5p1"), or null until it is measured.
            Apple's ssh is the client git, scp and Apple's tools run, and it
            reads the user's ~/.ssh/config whatever ssh is first on PATH. A
            host's ssh version only rises with its updates, so a recorded
            value stays a lower bound of what the host runs. The homes on a
            host render the post-quantum KexAlgorithms only when this version
            is 9.9 or later (home/core/ssh.nix). A NixOS host leaves it null:
            its client is nixpkgs' ssh, whose version its homes read from
            the package.
          '';
        };
        memory = lib.mkOption {
          type = types.nullOr (types.either types.ints.positive (types.enum [ "unknown" ]));
          description = "Memory in GiB read on the machine (MemTotal, hw.memsize), \"unknown\", or null for a phone or a cloud host, whose memory follows from its machine type.";
        };
        # Machines whose primary user's `nix` is iets' classic mode
        # (home/development/nix-classic.nix): a trial, stibnite first.
        nixClassic = lib.mkOption {
          type = types.bool;
          apply =
            v:
            assert lib.assertMsg (
              !v || config.primaryUser != null
            ) "${where}.nixClassic: true on a host without a primaryUser";
            v;
          description = "Whether the primary user's `nix` is iets' classic mode.";
        };
        machineCheck = lib.mkOption {
          type = types.enum [
            "build"
            "evaluate"
          ];
          default = "build";
          apply =
            v:
            let
              problem = machineCheckProblem name config.cloud v;
            in
            if problem == null then v else throw problem;
          description = "What the host's machine check does with its configuration: \"build\" builds the toplevel, \"evaluate\" builds a text file of the toplevel's drvPath, so the configuration, its assertions and every fleet obligation are evaluated without building the host.";
        };
        stateVersion = lib.mkOption {
          type = types.nullOr (types.either types.ints.positive types.str);
          apply =
            v:
            assert lib.assertMsg
              (
                {
                  darwin = builtins.isInt v;
                  nixos = builtins.isString v;
                  android = v == null;
                }
                .${config.class}
              )
              "${where}.stateVersion: ${builtins.toJSON v} does not fit a ${config.class} host (darwin an integer, nixos a release string, android null)";
            v;
          description = "The host's state version, which nixos.base and darwin.base set as system.stateVersion.";
        };

        class = lib.mkOption {
          readOnly = true;
          type = types.enum [
            "nixos"
            "darwin"
            "android"
          ];
          description = "The host's kind, derived from `system`.";
        };
        fqdn = lib.mkOption {
          readOnly = true;
          type = types.str;
          description = "The host's name under the fleet domain.";
        };
        address = lib.mkOption {
          readOnly = true;
          type = types.str;
          description = "The host's overlay address, derived from its name.";
        };
        # The one address every deploy path names for this machine: clan's
        # own targetHost (darwin machine modules), the inventory's
        # deploy.targetHost where a NixOS machine sets one, and the fleet
        # deployer's reachability probe. A NixOS host's clan default,
        # root@<networking.fqdn>, equals it only while clan's meta.domain is
        # the fleet domain (clan/meta.nix).
        targetHost = lib.mkOption {
          readOnly = true;
          type = types.nullOr types.str;
          description = "`<deployUser>@<fqdn>`, or null without a deployUser.";
        };
        # It alone decides the machine's nix-eval-jobs: iets or stock, and
        # iets' bound, by flake.lib.nixEvalJobsBoundRules
        # (modules/lib/nix-eval-jobs-host.nix).
        memoryGiB = lib.mkOption {
          readOnly = true;
          type = types.nullOr (types.either types.ints.positive (types.enum [ "unknown" ]));
          description = "Memory in GiB of a host that runs Nix (a cloud host's from its machine type), \"unknown\", or null for a phone.";
        };
        # Whether clan holds the host's machine key: the committed flake
        # source, never the working tree, is read.
        enrolled = lib.mkOption {
          readOnly = true;
          type = types.bool;
          description = "Whether sops/machines/<name> exists in the committed flake source.";
        };
        cloud = lib.mkOption {
          readOnly = true;
          type = types.nullOr (
            types.submodule {
              options = {
                provider = lib.mkOption { type = types.str; };
                type = lib.mkOption { type = types.str; };
                enabled = lib.mkOption { type = types.bool; };
              };
            }
          );
          description = "The host's cloud provider, machine type and whether its server exists, or null.";
        };
      };

      config = {
        class =
          if config.system == null then
            "android"
          else if lib.hasSuffix "-darwin" config.system then
            "darwin"
          else
            "nixos";
        fqdn = "${name}.${fleet.domain}";
        address = mesh.addressOf mesh.instance name;
        primaryUser =
          let
            primaries = lib.attrNames (lib.filterAttrs (_: a: a.primary) config.users);
          in
          assert lib.assertMsg (lib.length primaries <= 1)
            "flake.fleet.hosts.${name}.users: at most one attachment has primary = true, found ${lib.concatStringsSep ", " primaries}";
          if primaries == [ ] then null else lib.head primaries;
        targetHost = if config.deployUser == null then null else "${config.deployUser}@${config.fqdn}";
        memoryGiB =
          let
            runsNix = config.class != "android";
          in
          if config.cloud != null then
            assert lib.assertMsg (
              config.memory == null
            ) "${where}.memory: set on a cloud host, whose memory follows from its machine type";
            cloudMachineMemoryGiB.${config.cloud.type}
              or (throw "${where}.memoryGiB: cloud machine type ${config.cloud.type} has no memory in flake.lib.cloudMachineMemoryGiB")
          else
            assert lib.assertMsg (runsNix == (config.memory != null))
              "${where}.memoryGiB: ${builtins.toJSON config.memory} is not ${
                if runsNix then "a positive number of GiB or \"unknown\"" else "unset for an android member"
              }";
            config.memory;
        enrolled = builtins.pathExists (self + "/sops/machines/${name}");
        cloud = cloudRecords.${name} or null;
      };
    };
in
{
  options.flake.fleet.hosts = lib.mkOption {
    type = types.attrsOf (types.submodule hostModule);
    description = "The fleet's host registry: one record per member.";
  };

  config.flake.fleet.hosts = {
    cinnabar = {
      system = "x86_64-linux";
      endpoints = [ "cinnabar.scientistexperience.net" ];
      publicIPv4 = "49.13.68.78";
      meshCrypto = "pq";
      deployUser = "root";
      services = [
        "matrix"
        "hermes"
        "ntfy"
        "omnigraph"
        "radicle"
      ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:93db:4344:343b";
        memberId = "db4344343b";
      };
      memory = null; # cloud
      nixClassic = false;
      stateVersion = "25.05";
      tags = [
        "nixos"
        "cloud"
        "hetzner"
        "controller"
      ];
      description = "Primary VPS, zerotier controller";
    };
    electrum = {
      system = "x86_64-linux";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "root";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:93d1:7e6d:27cc";
        memberId = "d17e6d27cc";
      };
      memory = null; # cloud
      nixClassic = false;
      stateVersion = "25.05";
      tags = [
        "nixos"
        "cloud"
        "hetzner"
        "peer"
      ];
      description = "Secondary test VM, zerotier peer";
    };
    galena = {
      system = "x86_64-linux";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "root";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:9315:c67a:dec9";
        memberId = "15c67adec9";
      };
      memory = null; # cloud
      nixClassic = false;
      stateVersion = "25.05";
      tags = [
        "nixos"
        "cloud"
        "gcp"
        "peer"
      ];
      description = "GCP CPU node (e2-standard-8), zerotier peer";
    };
    scheelite = {
      system = "x86_64-linux";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "root";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:9380:46d5:3400";
        memberId = "8046d53400";
      };
      memory = null; # cloud
      nixClassic = false;
      # Its closure, with the NVIDIA driver, is not built or kept on the CI
      # builder while no server exists.
      machineCheck = "evaluate";
      stateVersion = "25.05";
      tags = [
        "nixos"
        "cloud"
        "gcp"
        "gpu"
        "peer"
      ];
      description = "GCP GPU node (n1-standard-8, T4), zerotier peer";
    };
    magnetite = {
      system = "x86_64-linux";
      endpoints = [ "magnetite.scientistexperience.net" ];
      publicIPv4 = "49.12.12.74";
      publicIPv6 = "2a01:4f8:c17:ee12::1";
      meshCrypto = "pq";
      deployUser = "root";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:930f:39db:40d2";
        memberId = "0f39db40d2";
      };
      memory = null; # cloud
      nixClassic = false;
      stateVersion = "25.05";
      tags = [
        "nixos"
        "cloud"
        "hetzner"
        "peer"
      ];
      description = "Build infrastructure server (niks3, nixbot, Gitea)";
    };
    pyrite = {
      system = "x86_64-linux";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "root";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:937e:8067:8028";
        memberId = "7e80678028";
      };
      memory = 16;
      nixClassic = false;
      stateVersion = "26.05";
      tags = [
        "nixos"
        "workstation"
        "laptop"
        "peer"
      ];
      description = "Apple MacBookPro14,1 bare-metal NixOS laptop, zerotier peer";
    };
    stibnite = {
      system = "aarch64-darwin";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "crs58";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:9324:19d9:3451";
        memberId = "2419d93451";
      };
      memory = 64;
      nixClassic = true;
      sshClientVersion = "10.5p1";
      stateVersion = 4;
      tags = [
        "darwin"
        "workstation"
        "laptop"
        "deployer-workstation"
      ];
      description = "crs58's primary workstation, deployment controller";
    };
    blackphos = {
      system = "aarch64-darwin";
      endpoints = [ ];
      deployUser = "crs58";
      services = [ ];
      memory = "unknown";
      nixClassic = false;
      stateVersion = 4;
      tags = [
        "darwin"
        "workstation"
        "laptop"
        "fleet"
      ];
      description = "reserved name with no machine, for the next MacBook; its configuration (raquel primary user, crs58 admin) is that machine's template";
    };
    argentum = {
      system = "aarch64-darwin";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "cameron";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:93f7:54d5:ad7e";
        memberId = "f754d5ad7e";
      };
      memory = 8;
      nixClassic = false;
      sshClientVersion = "10.5p1";
      stateVersion = 4;
      tags = [
        "darwin"
        "workstation"
        "laptop"
        "fleet"
      ];
      description = "christophersmith's laptop (primary user), cameron admin";
    };
    rosegold = {
      system = "aarch64-darwin";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "cameron";
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:9315:3431:ee8";
        memberId = "1534310ee8";
      };
      memory = 8;
      nixClassic = false;
      sshClientVersion = "10.5p1";
      stateVersion = 4;
      tags = [
        "darwin"
        "workstation"
        "laptop"
        "fleet"
      ];
      description = "janettesmith's laptop (primary user), cameron admin";
    };
    pixel7 = {
      system = null;
      endpoints = [ ];
      deployUser = null;
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:939f:c45d:577c";
        memberId = "9fc45d577c";
      };
      memory = null;
      nixClassic = false;
      stateVersion = null;
    };
    pixel11 = {
      system = null;
      endpoints = [ ];
      deployUser = null;
      services = [ ];
      zerotier = {
        address = "fddb:4344:343b:14b9:399:933c:8999:9bb8";
        memberId = "3c89999bb8";
      };
      memory = null;
      nixClassic = false;
      stateVersion = null;
    };
  };

  config.flake.lib.hosts = config.flake.fleet.hosts;

  config.flake.lib.machineCheckProblem = machineCheckProblem;

  config.flake.lib.meshCryptoProblem = meshCryptoProblem;

  # Every host that builds a Nix configuration, and its system: the phones
  # carry none.
  config.flake.lib.machineSystems = lib.mapAttrs (_: h: h.system) (
    lib.filterAttrs (_: h: h.system != null) config.flake.fleet.hosts
  );

  # The service labels each host has parked: those whose clan service's
  # `default` role sets `enable` to false for the host. This is the one place
  # that decision is made.
  config.flake.lib.parkedServices =
    let
      # Label -> the clan service instance whose `enable` parks it.
      parkable = {
        hermes = "hermes-agent";
      };
      parked =
        name: label:
        parkable ? ${label}
        && (
          let
            role = config.flake.clan.inventory.instances.${parkable.${label}}.roles.default;
            values = config.flake.lib.inventorySettingValues "enable";
          in
          !lib.last (
            [ true ] ++ values (role.settings or { }) ++ values (role.machines.${name}.settings or { })
          )
        );
    in
    lib.mapAttrs (name: host: lib.filter (parked name) host.services) config.flake.fleet.hosts;

  # The service labels each host publishes: its `services` without the parked
  # ones. Sites and names read it instead of `services`.
  config.flake.lib.publishedServices = lib.mapAttrs (
    name: host: lib.subtractLists config.flake.lib.parkedServices.${name} host.services
  ) config.flake.fleet.hosts;

  config.flake.lib.meshRecords = lib.concatLists (
    lib.mapAttrsToList (
      hostName: host:
      [
        {
          name = host.fqdn;
          inherit (host) address;
        }
      ]
      ++ map (label: {
        name = "${label}.${fleet.domain}";
        inherit (host) address;
      }) config.flake.lib.publishedServices.${hostName}
    ) config.flake.fleet.hosts
    ++ [ config.flake.lib.meshWebRecords ]
  );
}
