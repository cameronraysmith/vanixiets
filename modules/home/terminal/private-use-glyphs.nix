{ ... }:
{
  flake.modules.homeManager.terminal =
    { lib, ... }:
    {
      options.vanixiets.terminal.drawsPrivateUseGlyphs = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = ''
          Whether the terminal that shows this home draws Unicode
          private-use characters (U+E000 to U+F8FF and planes 15 and 16),
          where Nerd Font and Powerline icons live. A home whose terminal
          draws them as empty boxes sets it false, and parts that emit them
          read it as
          `config.vanixiets.terminal.drawsPrivateUseGlyphs or true` and
          switch to a plain mode or plain strings of the tool's own
          settings. A tool not wired to it still emits such glyphs.
        '';
      };
    };
}
