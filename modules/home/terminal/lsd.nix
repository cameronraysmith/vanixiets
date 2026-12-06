{ ... }:
{
  flake.modules.homeManager.terminal =
    { config, lib, ... }:
    {
      programs.lsd = {
        enable = true;
        enableBashIntegration = true;
        enableZshIntegration = true;
        settings = lib.mkIf (!(config.vanixiets.terminal.drawsPrivateUseGlyphs or true)) {
          icons.theme = "unicode";
        };
      };
    };
}
