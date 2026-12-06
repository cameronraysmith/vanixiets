{ ... }:
{
  flake.modules.homeManager.terminal =
    { config, pkgs, ... }:
    {
      programs.nnn = {
        enable = true;
        package = pkgs.nnn.override {
          withNerdIcons = config.vanixiets.terminal.drawsPrivateUseGlyphs or true;
        };
        plugins = {
          mappings = {
            K = "preview-tui";
          };
          src = pkgs.nnn + "/plugins";
        };
      };
    };
}
