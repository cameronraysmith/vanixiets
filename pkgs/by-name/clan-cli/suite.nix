# clan-core's clan-pytest-with-core for the clan-cli package, built from
# clan-core's own flake at the revision `flake` locks, with no input followed,
# so its offline fixture matches clan-core's lock; with `plain = true` it is
# clan-core's unoverridden suite. Not a check: it needs about 25 minutes on
# pyrite. Usage is in README.md.
{
  flake,
  system ? "x86_64-linux",
  plain ? false,
}:
let
  fleet = builtins.getFlake flake;
  locked = (builtins.fromJSON (builtins.readFile "${fleet}/flake.lock")).nodes.clan-core.locked;
  clanCore = builtins.getFlake "${locked.url}?narHash=${locked.narHash}";
  own = clanCore.packages.${system}.clan-cli;
  cli = if plain then own else own.override { inherit (fleet.legacyPackages.${system}) age; };
in
cli.tests.clan-pytest-with-core
