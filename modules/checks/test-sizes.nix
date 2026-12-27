# perSystem.testSizes: each check's and runtime test's declared size class
# (openspec/changes/declare-test-size-classes, design D1 and D2), defined as
# literal data in the module that defines the check or test, keyed by its
# attribute name. `class` is the class of one cold run as the
# preferences-nix-checks-architecture skill's references/test-sizes.md defines
# it; `measured = false` marks a class no run backs yet (design D4); `reason`
# records why a check is large, or why a class is what it is. `guestMemoryMiB`
# makes the weekly run ask for memory before it starts a runtime test.
#
# Entries are literal or depend only on `system`: reading them must force no
# derivation and no nixpkgs. The option is not transposed into a flake output.
#
# flake.lib.testSizeLimits holds each class's limit in seconds, the timeouts
# Bazel implies for its test sizes; modules/vm-tests/default.nix gives every
# runtime test its class limit as the driver's globalTimeout (design D3).
# flake.lib.enormousTests lists the x86_64-linux runtime tests declared
# enormous. flake.lib.checkSizes maps every check of the two gated systems,
# by the attribute path nixbot records (`checks.<system>.<name>`), to its
# `class` and `measured`; fleet-alert's CheckOutgrewItsClass and
# ChecksReadyToClassify render their per-check lists from it.
# flake.lib.checkSizeDeclarations adds where each entry is declared, which
# `just nix classify-ready` prints.
{
  config,
  lib,
  flake-parts-lib,
  withSystem,
  self,
  ...
}:
let
  testSizeLimits = {
    small = 60;
    medium = 300;
    large = 900;
    enormous = 3600;
  };
  entry = lib.types.submodule {
    options = {
      class = lib.mkOption {
        type = lib.types.enum [
          "small"
          "medium"
          "large"
          "enormous"
        ];
        description = "The size class of one cold run.";
      };
      reason = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Why the test has this class; required for a large check.";
      };
      measured = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether a measured run backs the class.";
      };
      guestMemoryMiB = lib.mkOption {
        type = lib.types.nullOr lib.types.ints.positive;
        default = null;
        description = "A runtime test's memory: the sum its VMs are configured with, or a measured peak recorded beside it. The weekly run starts the test only with this much and a margin usable; null starts it unasked.";
      };
    };
  };
  entries =
    kind:
    lib.mkOption {
      type = lib.types.attrsOf entry;
      default = { };
      description = "Declared size classes of this system's ${kind}, keyed by attribute name.";
    };
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption {
    _file = ./test-sizes.nix;
    options.testSizes = {
      checks = entries "checks";
      vmTests = entries "vmTests";
      darwinVmTests = entries "darwinVmTests";
    };
  };

  config.flake.lib = {
    inherit testSizeLimits;
    enormousTests = withSystem "x86_64-linux" (
      { config, ... }:
      lib.attrNames (lib.filterAttrs (_: e: e.class == "enormous") config.testSizes.vmTests)
    );
    # Every x86_64-linux runtime test's class, limit and memory, which
    # enormous-tests.service reads from the revision it builds and records
    # beside each result (design D11).
    runtimeTestSizes = withSystem "x86_64-linux" (
      { config, ... }:
      lib.mapAttrs (_: e: {
        inherit (e) class guestMemoryMiB;
        limit = testSizeLimits.${e.class};
      }) config.testSizes.vmTests
    );
    # The systems nixbot's gate builds; only the entries are read, so no
    # check is evaluated.
    checkSizes = lib.listToAttrs (
      lib.concatMap (
        system:
        withSystem system (
          { config, ... }:
          lib.mapAttrsToList (
            name: e: lib.nameValuePair "checks.${system}.${name}" { inherit (e) class measured; }
          ) config.testSizes.checks
        )
      ) config.flake.lib.gatedSystems
    );
    # The file of the definition holding each gated check's entry,
    # relative to the flake's root, and the line of its name when that
    # definition is an attribute set written out literally. The line is null
    # when the names are generated, as in a mapAttrs. A definition under mkIf
    # or mkMerge, as a module-level mkIf leaves it, is unwrapped first.
    checkSizeDeclarations =
      let
        plain =
          v:
          {
            "if" = if v.condition then plain v.content else [ ];
            merge = lib.concatMap plain v.contents;
            override = plain v.content;
            order = plain v.content;
          }
          .${v._type or ""} or [ v ];
      in
      lib.listToAttrs (
        lib.concatMap (
          system:
          withSystem system (
            { options, ... }:
            lib.concatMap (
              d:
              lib.concatMap (
                value:
                map (
                  name:
                  lib.nameValuePair "checks.${system}.${name}" (
                    config.flake.lib.checkSizes."checks.${system}.${name}"
                    // {
                      file = lib.removePrefix "${self.outPath}/" (builtins.head (lib.splitString ", via " d.file));
                      line = (builtins.unsafeGetAttrPos name value).line or null;
                    }
                  )
                ) (builtins.attrNames value)
              ) (plain d.value)
            ) options.testSizes.checks.definitionsWithLocations
          )
        ) config.flake.lib.gatedSystems
      );
  };
}
