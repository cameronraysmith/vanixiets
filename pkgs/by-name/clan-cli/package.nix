# clan-core's command-line tool as this flake's clan-core input builds it.
# Every consumer takes this package, never clan-core's own;
# checks.x86_64-linux.clan-cli-age holds that, and that the age its wrapper
# puts first on the tool's PATH is new enough (README.md). clan-core's
# passthru.tests are dropped: their offline fixture pins the narHashes of
# clan-core's own lock, which the inputs this flake makes clan-core follow do
# not match. Plain `//` merging builds it: a helper through overrideAttrs
# restores them.
{
  inputs,
  stdenv,
}:
let
  cli = inputs.clan-core.packages.${stdenv.hostPlatform.system}.default;
in
removeAttrs cli [ "tests" ]
// {
  passthru = removeAttrs cli.passthru [ "tests" ];
  meta = cli.meta // {
    description = "clan-core's clan command-line tool; not nixpkgs' clan-cli";
  };
}
