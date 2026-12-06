# Enhanced starship prompt configuration
# Note: starship-jj intentionally EXCLUDED (see rationale below)
{ ... }:
{
  flake.modules = {
    homeManager.development =
      {
        pkgs,
        config,
        lib,
        flake,
        ...
      }:
      let
        plain = !(config.vanixiets.terminal.drawsPrivateUseGlyphs or true);
      in
      {
        programs.starship = {
          enable = true;
          # The shipped no-nerd-font preset leaves the Powerline branch glyph
          # U+E0A0 on the enabled git_branch and jj_bookmark modules; their
          # symbols are the shipped plain-text-symbols preset's.
          presets = lib.mkIf plain [ "no-nerd-font" ];
          # catppuccin.enable = true;  # Optional: uncomment if using catppuccin theme
          settings = {
            command_timeout = 2000;
            scan_timeout = 50;
            aws.disabled = true;
            gcloud.disabled = true;
            git_branch = lib.mkIf plain { symbol = "git "; };
            jj_bookmark = lib.mkIf plain { symbol = "jj "; };

            # starship-jj INTENTIONALLY EXCLUDED
            # Rationale:
            # - Custom Rust package requiring full Rust toolchain compilation
            # - Long compile time (10-30 minutes depending on hardware)
            # - Non-essential functionality (enhanced jujutsu integration for prompt)
            # - Basic starship configuration provides 95% of value without starship-jj overhead
            # - Enhanced jujutsu prompt can be added later if needed without blocking deployment
            #
            # Original vanixiets configuration (commented out):
            # custom.jj = {
            #   command = "prompt";
            #   format = "$output";
            #   ignore_timeout = true;
            #   shell = [
            #     "starship-jj"
            #     "--ignore-working-copy"
            #     "starship"
            #   ];
            #   use_stdin = false;
            #   when = true;
            # };
          };
        };
      };
  };
}
