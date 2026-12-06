# Yazi terminal file manager with shell integrations
{ ... }:
{
  flake.modules = {
    homeManager.shell =
      {
        pkgs,
        config,
        lib,
        flake,
        ...
      }:
      let
        plain = !(config.vanixiets.terminal.drawsPrivateUseGlyphs or true);
        noSeparator = {
          open = "";
          close = "";
        };
      in
      {
        programs.yazi = {
          enable = true;
          shellWrapperName = "y";
          enableBashIntegration = true;
          enableNushellIntegration = true;
          enableZshIntegration = true;
          settings = {
            preview.tab_size = 2;
            mgr = {
              show_hidden = true;
              show_symlink = true;
              sort_by = "natural";
              sort_dir_first = true;
            };
          };
          # Yazi ships no plain mode. Its file icons are emptied, and the
          # other private-use strings of its shipped theme preset are set to
          # plain ones; a key left out or added upstream later still draws
          # its preset glyph. catppuccin's yazi module writes the whole
          # theme.toml and offers no way to add keys, so it is off here and
          # yazi keeps its preset colours.
          theme = lib.mkIf plain {
            icon = {
              globs = [ ];
              dirs = [ ];
              files = [ ];
              exts = [ ];
              conds = [ ];
            };
            tabs = {
              sep_inner = noSeparator;
              sep_outer = noSeparator;
            };
            indicator.padding = noSeparator;
            status = {
              sep_left = noSeparator;
              sep_right = noSeparator;
            };
            which.separator = " - ";
            notify = {
              icon_info = "i";
              icon_warn = "!";
              icon_error = "x";
            };
            cmp = {
              icon_file = "";
              icon_folder = "/";
              icon_command = ">";
            };
          };
        };
        catppuccin.yazi.enable = lib.mkIf plain false;
      };
  };
}
