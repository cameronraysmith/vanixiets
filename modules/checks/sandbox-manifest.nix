# devshell-<name>-inputs: the inputDerivation of each dev shell a sandbox
# profile lists, whose closure holds the shell's build inputs for nixbot to
# upload. sandbox-manifest: the output of each check in `entries`, written
# without string context so the manifest's closure is the file alone, in lines
# consumers parse with bash `read` (a change to their shape changes `format`).
# Its drvPath moves with every listed path: a change moving one declares this
# check in its own drv-delta.txt, never in modules/apps/drv-diff-base-allow.txt.
{ config, lib, ... }:
let
  profiles = config.flake.lib.sandboxSetupProfiles;
  published = system: lib.elem system config.flake.lib.sandboxPointer.systems;
  devShells = lib.unique (lib.concatMap (p: p.devShells) (lib.attrValues profiles));
in
{
  perSystem =
    {
      config,
      pkgs,
      self',
      system,
      ...
    }:
    let
      entries = [
        {
          line = "setup sandbox-setup";
          check = "package-sandbox-setup";
        }
        {
          line = "setup claude-sandbox-setup";
          check = "package-claude-sandbox-setup";
        }
      ]
      ++ map (profile: {
        line = "home ${profile}";
        check = "home-manager-${profile}";
      }) (lib.attrNames profiles)
      ++ map (shell: {
        line = "devshell ${shell}";
        check = "devshell-${shell}-inputs";
      }) devShells
      ++ [
        {
          line = "inputs";
          check = "flake-input-sources";
        }
      ];
      missing = lib.filter (e: !(config.checks ? ${e.check})) entries;
    in
    {
      testSizes.checks = lib.optionalAttrs (published system) {
        devshell-default-inputs = {
          class = "medium";
          measured = false;
        };
        sandbox-manifest = {
          class = "medium";
          measured = false;
        };
      };
      checks = lib.optionalAttrs (published system) (
        lib.listToAttrs (
          map (
            shell: lib.nameValuePair "devshell-${shell}-inputs" self'.devShells.${shell}.inputDerivation
          ) devShells
        )
        // {
          sandbox-manifest =
            assert lib.assertMsg (missing == [ ])
              "sandbox-manifest lists checks that checks.${system} does not have: ${
                lib.concatMapStringsSep ", " (e: e.check) missing
              }";
            pkgs.writeText "sandbox-manifest-${system}" (
              lib.concatLines (
                [
                  "format 1"
                  "system ${system}"
                ]
                ++ map (
                  e: "${e.line} ${builtins.unsafeDiscardStringContext config.checks.${e.check}.outPath}"
                ) entries
              )
            );
        }
      );
    };
}
