# Direnv with nix-direnv and direnv-instant for async shell integration
#
# direnv-instant makes shell prompts non-blocking by running direnv export
# asynchronously in a daemon. When builds take longer than mux_delay, it
# spawns a tmux pane showing progress.
{ config, inputs, ... }:
let
  flakeLib = config.flake.lib;
  content =
    {
      lib,
      pkgs,
      ...
    }:
    {
      # Import direnv-instant home-manager module
      # Provides programs.direnv-instant options and shell integration
      imports = [ inputs.direnv-instant.homeModules.direnv-instant ];

      programs.direnv = {
        enable = true;
        nix-direnv = {
          enable = true;
          # The fleet's Nix by absolute path, never the `nix` on PATH (flake.lib.nixDirenv).
          package = flakeLib.nixDirenv pkgs;
        };
        config.global = {
          warn_timeout = "10m";
          hide_env_diff = true;
        };
        # Layouts (nix-direnv's flake profiles and caches) live under the
        # account's cache rather than in the project's .direnv, so `use flake`
        # also works in repositories this account can read but not write, such
        # as a host-shared ghq tree.
        #
        # nix-direnv 3.2.0 touches every flake-profile-* in the layout on a
        # cached load, the profile's .rc among them, and every shell or agent
        # in the project watches that .rc. Each load therefore makes all the
        # other shells and agents reload at their next prompt, and their loads
        # do the same to it, so `direnv: loading` repeats with no file changed
        # (nix-community/nix-direnv#786). Upstream removed the refresh after
        # 3.2.0 (94e4fe0); direnvrc is sourced after nix-direnv, so this
        # definition replaces it. Delete it with the release that carries
        # 94e4fe0 (deploy-stock-nix fails then).
        stdlib = ''
          direnv_layout_dir() {
            local hash
            hash=$(printf '%s' "$PWD" | ${pkgs.coreutils}/bin/sha256sum | ${pkgs.coreutils}/bin/cut -c1-32)
            printf '%s\n' "''${XDG_CACHE_HOME:-$HOME/.cache}/direnv/layouts/$hash-''${PWD##*/}"
          }
          _nix_refresh_gcroots() { :; }
        '';
      };

      programs.direnv-instant = {
        enable = true;
        package =
          inputs.direnv-instant.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs
            (old: {
              # One daemon and env file per directory would serve every shell
              # in the format of whichever started it; keying the runtime dir
              # by shell too keeps fish and zsh in one project apart.
              patches = (old.patches or [ ]) ++ [ ./direnv-instant-per-shell-runtime-dir.patch ];
              # Held back: blocking_envrc_calls_tmux hung in the darwin sandbox with nixpkgs 26.05.
              # Open: whether it still hangs; upstream has no fix and no CI on macOS.
              # Next: one build on a Mac without the skip.
              checkFlags = (old.checkFlags or [ ]) ++ [
                "--skip"
                "blocking_envrc"
              ];
            });
        enableZshIntegration = true;
        enableFishIntegration = true;
        settings = {
          use_cache = true;
          mux_delay = 5;
        };
      };

      # direnv-instant formats its output for DIRENV_INSTANT_SHELL, which its
      # fish hook exports and its bash and zsh hooks never set, so a bash or
      # zsh started under fish evals fish syntax (`(eval):1: unmatched "`).
      programs.zsh.initContent = lib.mkBefore "export DIRENV_INSTANT_SHELL=zsh";
      programs.bash.initExtra = lib.mkBefore "export DIRENV_INSTANT_SHELL=bash";
    };
in
{
  flake.modules.homeManager = flakeLib.exportAs {
    key = "direnv";
    names = [
      "terminal"
      "direnv"
    ];
    module = content;
  };
}
