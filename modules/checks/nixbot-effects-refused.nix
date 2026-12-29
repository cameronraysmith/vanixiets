# magnetite's nixbot starts no effect of a repository in flake.lib.nixbotProjects,
# whatever that repository defines. The patched nixbot, with the environment and
# the secrets files of magnetite's unit, is asked to run an effect of each kind
# for each of them, and for sciexp/orbifold, whose effects do start. The cases
# are in ./nixbot-effects-refused/test_effects_refused.py.
{ config, inputs, ... }:
let
  flakeLib = config.flake.lib;
  inherit (config.flake) nixosConfigurations;
in
{
  perSystem =
    {
      lib,
      pkgs,
      system,
      ...
    }:
    lib.mkIf (system == "x86_64-linux") {
      testSizes.checks.nixbot-effects-refused = {
        class = "small";
        measured = false;
      };

      checks.nixbot-effects-refused =
        let
          magnetite = nixosConfigurations.magnetite.config;
          nixbot = inputs.nixbot.packages.${system}.nixbot.overridePythonAttrs (old: {
            patches = (old.patches or [ ]) ++ flakeLib.nixbotPatches;
          });
          python = nixbot.pythonModule.withPackages (ps: [
            nixbot
            ps.pytest
          ]);
          server = pkgs.writeText "server.json" (
            builtins.toJSON {
              environment = {
                inherit (magnetite.systemd.services.nixbot.environment) NIXBOT_EFFECTS_NEED_SECRETS;
              };
              secretFiles = lib.attrNames magnetite.services.nixbot.effects.perRepoSecretFiles;
              refused = lib.concatMap (project: project.names) flakeLib.nixbotProjects;
            }
          );
        in
        pkgs.runCommand "nixbot-effects-refused" { nativeBuildInputs = [ python ]; } ''
          cp ${./nixbot-effects-refused/test_effects_refused.py} test_effects_refused.py
          export HOME=$TMPDIR
          SERVER=${server} python -m pytest -p no:cacheprovider -q test_effects_refused.py
          touch $out
        '';
    };
}
