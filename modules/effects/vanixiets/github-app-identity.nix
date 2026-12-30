{
  # The commit identity of the App's bot user (./github-app-token.sh), as which
  # ./pull-request-notes.nix writes its notes commits.
  flake.lib.flakeUpdaterIdentity = {
    name = "vanixiets-flake-updater[bot]";
    email = "246545483+vanixiets-flake-updater[bot]@users.noreply.github.com";
  };
}
