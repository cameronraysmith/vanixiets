{
  self,
  config,
  lib,
  ...
}:
{
  perSystem =
    { system, pkgs, ... }:
    let
      inventory = self.clan.inventory.machines;
      hosts = self.lib.hosts;
      machineSystems = self.lib.machineSystems;

      machineDirs =
        machineClass:
        builtins.attrNames (
          lib.filterAttrs (_: type: type == "directory") (builtins.readDir ../machines/${machineClass})
        );

      inventoryNamesFor =
        machineClass:
        builtins.attrNames (lib.filterAttrs (_: machine: machine.machineClass == machineClass) inventory);

      nixosForSystem = lib.filterAttrs (
        name: machine: machine.machineClass == "nixos" && machineSystems.${name} == system
      ) inventory;

      darwinForSystem = lib.filterAttrs (
        name: machine: machine.machineClass == "darwin" && machineSystems.${name} == system
      ) inventory;

      # A host whose machineCheck is "evaluate" gets the form of
      # vm-test-evaluates.nix: a text file holding its toplevel's drvPath with
      # the string context discarded. Evaluating it evaluates the toplevel,
      # and so the host's assertions; building it builds nothing of the host.
      machineCheckOf =
        checkName: name: toplevel:
        if hosts.${name}.machineCheck == "build" then
          toplevel
        else
          pkgs.writeText checkName (
            builtins.addErrorContext "while evaluating ${name}'s toplevel (checks.${system}.${checkName})" (
              builtins.unsafeDiscardStringContext toplevel.drvPath
            )
          );

      # The judges registered in fleetObligations, each beside its definition
      # (modules/lib/fleet-obligations.nix). Literal, so that adding or
      # removing one is a deliberate edit here as well as at its registration.
      registeredObligations = [
        "cacheNixosOrgObligations"
        "commitSigningObligations"
        "compositionRoutes"
        "deployRecordObligations"
        "fleetConvergence"
        "fleetDeployer"
        "harmoniaGcObligations"
        "hermesAgentObligations"
        "hetznerBootLoader"
        "kanidmSecrets"
        "loginEnvelope"
        "loginKeyFloor"
        "meshHostFilesObligations"
        "meshHostsObligations"
        "networkTargetObligations"
        "nixEvalJobsObligations"
        "omnigentFleetObligations"
        "omnigraphAccess"
        "perUserMacDefaults"
        "postgresqlBackupObligations"
        "r2UsageObligations"
        "rauthySecrets"
        "resolverReloadObligations"
        "secret-rotation-entries"
        "serviceFilesBackupObligations"
        "sopsBootInstallObligations"
        "testAccounts"
        "topologyPorts"
        "totumKey"
        "webReach"
        "zenBrowserObligations"
        "zfsStoreSnapshots"
      ];
      registered = builtins.attrNames config.fleetObligations;

      # Every registered judge whose classes contain the configuration's class,
      # folded into one assertion that names each unmet judge. The class is
      # the configuration set being mapped, never the host's system string.
      # A judge reads the host's config and, through graphFailures, the
      # configuration's import graph.
      withFleetObligations =
        class: name: configuration: check:
        let
          machineConfig = configuration.config;
          unmet = lib.concatLists (
            lib.mapAttrsToList (
              key: entry:
              lib.optionals (lib.elem class entry.classes) (
                map (message: "${key}: ${message}") (
                  entry.failures name machineConfig
                  ++ entry.graphFailures class name machineConfig configuration.graph
                )
              )
            ) config.fleetObligations
          );
          hostFailures = map (a: a.message) (lib.filter (a: !a.assertion) machineConfig.assertions);
        in
        assert lib.assertMsg (unmet == [ ]) (
          "Fleet obligations unmet on ${name}:\n${lib.concatStringsSep "\n" unmet}"
          + lib.optionalString (hostFailures != [ ]) (
            "\n${name} assertion failures: ${lib.concatStringsSep "\n" hostFailures}"
          )
        );
        check;
    in
    assert lib.assertMsg (
      inventoryNamesFor "nixos" == builtins.attrNames self.nixosConfigurations
    ) "NixOS inventory names must match nixosConfigurations";
    assert lib.assertMsg (
      inventoryNamesFor "darwin" == builtins.attrNames self.darwinConfigurations
    ) "Darwin inventory names must match darwinConfigurations";
    assert lib.assertMsg (
      builtins.attrNames self.clan.machines == builtins.attrNames inventory
    ) "clan.machines names must match clan.inventory.machines";
    assert lib.assertMsg (
      machineDirs "nixos" == inventoryNamesFor "nixos"
    ) "modules/machines/nixos/ directories must match the NixOS inventory machines";
    assert lib.assertMsg (
      machineDirs "darwin" == inventoryNamesFor "darwin"
    ) "modules/machines/darwin/ directories must match the Darwin inventory machines";
    assert lib.assertMsg
      (lib.all (name: inventory ? ${name} && hosts.${name}.machineCheck == "build") (
        lib.attrNames self.lib.omnigentFleetObligations.expectedOwners
      ))
      "every machine carrying Omnigent fleet obligations must have a machine check that builds its toplevel";
    assert lib.assertMsg (
      self.lib.omnigraphAccess.problems == [ ]
    ) "flake.lib.omnigraphAccess: ${lib.concatStringsSep "; " self.lib.omnigraphAccess.problems}";
    assert lib.assertMsg (
      self.lib.fleetDeployer.problems == [ ]
    ) "flake.lib.fleetDeployer: ${lib.concatStringsSep "; " self.lib.fleetDeployer.problems}";
    assert lib.assertMsg (
      self.lib.fleetConvergence.problems == [ ]
    ) "flake.lib.fleetConvergence: ${lib.concatStringsSep "; " self.lib.fleetConvergence.problems}";
    assert lib.assertMsg (registered == registeredObligations)
      "fleetObligations keys must equal registeredObligations in modules/checks/machines.nix; missing: ${lib.concatStringsSep ", " (lib.subtractLists registered registeredObligations)}; unlisted: ${lib.concatStringsSep ", " (lib.subtractLists registeredObligations registered)}";
    {
      testSizes.checks =
        {
          x86_64-linux = {
            nixos-cinnabar.class = "small";
            nixos-electrum.class = "small";
            nixos-galena.class = "small";
            nixos-magnetite.class = "small";
            nixos-pyrite.class = "small";
            nixos-scheelite.class = "small";
          };
          aarch64-darwin = {
            darwin-argentum.class = "medium";
            darwin-blackphos.class = "medium";
            darwin-rosegold.class = "medium";
            darwin-stibnite.class = "medium";
          };
        }
        .${system} or { };
      checks =
        (lib.mapAttrs' (
          name: _:
          lib.nameValuePair "nixos-${name}" (
            withFleetObligations "nixos" name self.nixosConfigurations.${name} (
              machineCheckOf "nixos-${name}" name self.nixosConfigurations.${name}.config.system.build.toplevel
            )
          )
        ) nixosForSystem)
        // (lib.mapAttrs' (
          name: _:
          lib.nameValuePair "darwin-${name}" (
            withFleetObligations "darwin" name self.darwinConfigurations.${name} (
              machineCheckOf "darwin-${name}" name self.darwinConfigurations.${name}.system
            )
          )
        ) darwinForSystem);
    };
}
