# nix run .#apm-skills-index -- [--write], from the repository root.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.apm-skills-index = {
        type = "app";
        program = lib.getExe config.packages.apm-skills-index;
        meta.description = "Print or write pkgs/by-name/apm-skills-compose/skills.json, the skill index the compose's tree oracle checks";
      };
    };
}
