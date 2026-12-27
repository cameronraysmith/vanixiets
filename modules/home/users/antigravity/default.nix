{ ... }:
let
  content =
    {
      config,
      lib,
      pkgs,
      flake,
      ...
    }:
    {
      home.stateVersion = "23.11";

      # Never used: the profile declares no secrets, so sops-nix installs
      # nothing, but the `sandbox` aggregate requires the directory.
      vanixiets.sandbox.sopsDir = "/dev/shm/antigravity-sops";
      vanixiets.sandbox.workspaceDirectory = "/home/antigravity/cameronraysmith";

      # The platform owns ~/.bashrc and its agent appends to it, and the
      # person's terminal inherits NIX_PROFILES naming root's profile.
      vanixiets.sandbox.startupFile = "platform-append";
      vanixiets.sandbox.rewriteRootNixProfiles = true;
      vanixiets.sandbox.handOverShell = "fish";

      # The Antigravity app's terminal uses a font list fixed in the app,
      # with no font setting, and draws private-use glyphs as empty boxes.
      # Remove this line once the app offers a terminal font setting.
      vanixiets.terminal.drawsPrivateUseGlyphs = false;

      # The setup step (modules/apps/sandbox-setup.sh) activates as antigravity
      # and logs to the same directory, which that user can write.
      vanixiets.sandbox.bootstrapReport = {
        enable = true;
        directory = flake.lib.sandboxSetupProfiles.antigravity.logDirectory;
      };

      # The platform's gh launcher, first on PATH, owns the GitHub credentials
      # of its GitHub plugin; a git credential helper naming the profile's gh
      # would bypass it.
      programs.gh.gitCredentialHelper.enable = lib.mkForce false;

      # The platform's gh launcher writes its git credential helper with
      # `git config --global`, which needs a writable ~/.gitconfig, since
      # ~/.config/git/config is a store link (a home.file ~/.gitconfig would
      # be one too). Once ~/.gitconfig exists, the launcher's probe
      # `git config --global --get user.name|user.email` reads only that file,
      # and when either is empty it writes the connected account's identity,
      # which then overrides the profile's author. The file ~/.gitconfig
      # therefore carries the profile's user.name and user.email and nothing
      # else. Signing and every other setting stay in the home-manager file,
      # which git still reads.
      home.activation.gitconfigAuthor =
        let
          git = lib.getExe config.programs.git.package;
          inherit (config.programs.git.settings) user;
          seed = key: value: ''
            if [ "$(${git} config --file "$gitconfig" --get ${key})" != ${lib.escapeShellArg value} ]; then
              run ${git} config --file "$gitconfig" --replace-all ${key} ${lib.escapeShellArg value}
            fi
          '';
        in
        lib.hm.dag.entryAfter [ "writeBoundary" ] ''
          gitconfig=$HOME/.gitconfig
          if [ ! -L "$gitconfig" ] && { [ ! -e "$gitconfig" ] || [ -f "$gitconfig" ]; }; then
            ${seed "user.name" user.name}${seed "user.email" user.email}fi
        '';

      # ghq puts acquired repositories beside the cloned ones.
      programs.git.settings.ghq.root = "${config.vanixiets.sandbox.workspaceDirectory}/ghq";

      programs.agents-md.profile = "antigravity";
      programs.openspec.enable = true;
      programs.uv.enable = true;

      # Required tools with no standalone home module, as in claude-sandbox,
      # and the dev shell's own composer, which the setup step runs in the
      # checkout.
      home.packages = [
        flake.packages.${pkgs.stdenv.hostPlatform.system}.apm-context-compile
        pkgs.age
        pkgs.d2
        pkgs.duckdb
        pkgs.mermaid-cli
        pkgs.sops
      ];
    };
in
{
  flake.users.antigravity.contentPrivate = content;
}
