# perSystem.darwinVmTests, transposed to darwinVmTests.<system>: the darwin
# clone tests, run by hand on stibnite with `just host darwin-vm-test <name>`
# (pkgs/by-name/darwin-vm-test), never built as checks. A test with no
# testSizes.darwinVmTests entry fails evaluation, naming it. Each test gains
# its class, its limit and `variants`: the toplevel and exercised packages of
# the test itself (`default`) and of each mutant, which the app and
# checks/darwin-vm-test-evaluates.nix read.
{
  lib,
  flake-parts-lib,
  config,
  ...
}:
let
  inherit (config.flake.lib) testSizeLimits;
  inherit (lib) types;

  mutant = types.submodule {
    options = {
      configuration = lib.mkOption {
        type = types.nullOr types.raw;
        default = null;
        description = "A nix-darwin evaluation replacing the test's, or null to keep it.";
      };
      exercised = lib.mkOption {
        type = types.attrsOf types.package;
        default = { };
        description = "Exercised packages this mutant replaces, by name.";
      };
    };
  };

  test = types.submodule {
    options = {
      configuration = lib.mkOption {
        type = types.raw;
        description = "The nix-darwin evaluation (inputs.nix-darwin.lib.darwinSystem) the test activates.";
      };
      script = lib.mkOption {
        type = types.str;
        description = "Python run by darwin-vm-test with `machine` bound to a TartMachine.";
      };
      mutants = lib.mkOption {
        type = types.attrsOf mutant;
        default = { };
        description = "Variants the script must fail, by name.";
      };
      exercised = lib.mkOption {
        type = types.attrsOf types.package;
        default = { };
        description = "Packages the test runs, which a passing run records by output path.";
      };
    };
  };

  withVariants =
    system: sizes: name: t:
    let
      entry =
        sizes.${name}
          or (throw "darwinVmTests.${system}.${name} has no testSizes.darwinVmTests entry; declare its size class beside its definition");
      variant = configuration: exercised: {
        toplevel = configuration.config.system.build.toplevel;
        inherit exercised;
      };
    in
    builtins.seq entry (
      t
      // {
        inherit (entry) class;
        limit = testSizeLimits.${entry.class};
        variants = {
          default = variant t.configuration t.exercised;
        }
        // lib.mapAttrs (
          _: m:
          variant (if m.configuration == null then t.configuration else m.configuration) (
            t.exercised // m.exercised
          )
        ) t.mutants;
      }
    );
in
{
  options = {
    flake.darwinVmTests = lib.mkOption {
      type = types.attrsWith {
        elemType = types.lazyAttrsOf types.raw;
        lazy = true;
        placeholder = "system";
      };
      default = { };
      description = "See {option}`perSystem.darwinVmTests` for description and examples.";
    };

    perSystem = flake-parts-lib.mkPerSystemOption (
      { config, system, ... }:
      {
        _file = ./default.nix;
        options.darwinVmTests = lib.mkOption {
          type = types.lazyAttrsOf test;
          default = { };
          description = "Darwin clone tests, run by hand on stibnite, outside the pull-request checks output.";
          apply = lib.mapAttrs (withVariants system config.testSizes.darwinVmTests);
        };
      }
    );
  };

  config.transposition.darwinVmTests = { };
}
