{ inputs, lib, ... }:
{
  imports = [
    inputs.treefmt-nix.flakeModule
    inputs.git-hooks.flakeModule
  ];

  perSystem =
    {
      config,
      pkgs,
      self',
      ...
    }:
    let
      gateHook = config.pre-commit.settings.hooks.comment-gate;
    in
    {
      treefmt = {
        projectRootFile = "flake.nix";
        programs.nixfmt.enable = true;
        programs.just.enable = true;
      };

      proseGate.enable = true;

      # Size class of checks.treefmt, which treefmt-nix's flake module
      # generates.
      testSizes.checks.treefmt.class = "small";

      # Keep local hooks but don't inject checks.pre-commit into nix flake check,
      # because treefmt and gitleaks already run as individual checks with better
      # cache granularity.
      pre-commit.check.enable = false;
      pre-commit.settings = {
        package = pkgs.prek;
        hooks.treefmt.enable = true;
        # gitleaks' own staged scan stops at the first warning git writes and
        # still passes; this one parses git's diff before gitleaks sees it.
        hooks.gitleaks = {
          enable = true;
          entry = lib.getExe' self'.packages.vanixiets-publish "scan-staged-secrets";
          args = [ ];
        };
        hooks.comment-gate = {
          enable = true;
          name = "comment-gate";
          # The gate judges only the files prek names, so a filter narrower
          # than every file would leave staged files unjudged without a sign.
          entry =
            assert lib.assertMsg
              (
                gateHook.types == [ "file" ]
                && gateHook.types_or == [ ]
                && gateHook.files == ""
                && gateHook.excludes == [ ]
                && gateHook.exclude_types == [ ]
              )
              "modules/formatting.nix: the comment-gate hook must pass every file to the gate; it has types ${builtins.toJSON gateHook.types}, types_or ${builtins.toJSON gateHook.types_or}, files ${builtins.toJSON gateHook.files}, excludes ${builtins.toJSON gateHook.excludes}, exclude_types ${builtins.toJSON gateHook.exclude_types}";
            "${lib.getExe self'.packages.comment-gate} --hook";
          pass_filenames = true;
          verbose = true;
          after = [
            "treefmt"
            "gitleaks"
          ];
        };
      };

    };
}
