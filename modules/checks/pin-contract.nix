# pin-contract (openspec change automate-package-version-bumps, design D9):
# the package pin type of lib/pins.nix against valid and malformed fixtures
# (lib/pins.test.nix), and, for every package with a pin.json, its
# `passthru.pin`. Each package's pin is evaluated here, so a malformed one fails
# the check's evaluation. The realizer hashes a sourceBuild artifact and a
# fixedOutputHash companion through `nix-update --custom-dep`, which reads
# `<package>.<attribute>`, so each must name an attribute carrying an
# `outputHash`; whether it does is recorded here and asserted in the cases.
# Each remoteSkillHashes companion's skills are compared here with the
# apm.yml selection the apm-deps guard parses, and the problems are asserted
# empty in the cases.
{
  config,
  inputs,
  lib,
  ...
}:
{
  perSystem =
    {
      self',
      pkgs,
      system,
      ...
    }:
    let
      byName = ../../pkgs/by-name;
      pinned = lib.filter (name: builtins.pathExists (byName + "/${name}/pin.json")) (
        lib.attrNames (lib.filterAttrs (_: type: type == "directory") (builtins.readDir byName))
      );
      packagePins = lib.genAttrs pinned (name: self'.packages.${name}.passthru.pin);
      resolves = package: attr: self'.packages.${package}.${attr} or { } ? outputHash;
      fixedOutputs = lib.concatLists (
        lib.mapAttrsToList (
          name: pin:
          map (artifact: {
            at = "${name}.${artifact}";
            resolves = resolves name artifact;
          }) (lib.attrNames (lib.filterAttrs (_: entry: entry ? sourceBuild) pin.artifacts))
          ++ map (
            c:
            let
              inherit (c.kind.fixedOutputHash) package fodAttr;
            in
            {
              at = "${package}.${fodAttr}";
              resolves = resolves package fodAttr;
            }
          ) (lib.filter (c: c.kind ? fixedOutputHash) pin.companions)
        ) packagePins
      );
      remoteSkillMismatches = lib.concatLists (
        lib.mapAttrsToList (
          _: pin:
          config.flake.lib.pins.remoteSkillProblems {
            inherit pin;
            inherit (self'.packages.apm-skills-compose.deps.guard) remoteDeps;
          }
        ) packagePins
      );
      packageData = pkgs.writeText "package-pins.json" (
        builtins.toJSON { inherit packagePins fixedOutputs remoteSkillMismatches; }
      );
      check = config.flake.lib.mkEvalCheck pkgs {
        name = "pin-contract";
        testFile = pkgs.writeText "pin-contract.tests.nix" ''
          let
            lib = import ${inputs.nixpkgs}/lib;
          in
          (import ${../lib/pins.test.nix}).flake.lib.pinCases {
            inherit lib;
            inherit ((import ${../lib/pins.nix} { inherit lib; }).flake.lib) pins;
            inherit (lib.importJSON ${packageData}) packagePins fixedOutputs remoteSkillMismatches;
          }
        '';
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        pin-contract.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") { pin-contract = check; };
    };
}
