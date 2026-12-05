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
      # `git config --global`, which needs a writable global file, since
      # ~/.config/git/config is a store link; a home.file ~/.gitconfig would be
      # one too.
      home.activation.writableGitconfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [ ! -e "$HOME/.gitconfig" ] && [ ! -L "$HOME/.gitconfig" ]; then
          run touch "$HOME/.gitconfig"
        fi
      '';

      # ghq puts acquired repositories beside the cloned ones.
      programs.git.settings.ghq.root = "${config.vanixiets.sandbox.workspaceDirectory}/ghq";

      programs.openspec.enable = true;
      programs.uv.enable = true;

      # Required tools with no standalone home module, as in claude-sandbox.
      home.packages = [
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
