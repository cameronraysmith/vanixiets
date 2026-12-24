# The repository the converging hosts and the deploys read, as
# flake.lib.fleetConvergence.source; pkgs/by-name/clan-update-ask imports this
# file. `address` is https:// or SSH; for SSH the forge's host key must be
# declared on every host that reads the repository. `directory` holds the
# flake, "." for the repository's top. `credential` is the path, on each of
# those hosts, of a token for https:// or of a private key for SSH; null reads
# without one. The hand deploy uses the person's own git credentials instead.
{
  address = "https://github.com/cameronraysmith/vanixiets.git";
  directory = ".";
  credential = null;
}
