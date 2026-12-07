# clan-core's command-line tool with the fleet's age (pkgs/by-name/age) in
# place of the age it bundles. The wrapper puts the bundled age first on the
# tool's PATH, so `age-keygen` and the `age-plugin-tagpq` sops reaches are
# this one. Every consumer takes this package, never clan-core's own;
# checks.x86_64-linux.clan-cli-age holds both. clan-core's passthru.tests are
# dropped: their offline fixture pins the narHashes of clan-core's own lock,
# which the inputs this flake makes clan-core follow do not match (README.md).
# Plain `//` merging builds it: a helper through overrideAttrs restores them.
{
  inputs,
  stdenv,
  age,
}:
let
  cli = inputs.clan-core.packages.${stdenv.hostPlatform.system}.default.override { inherit age; };
in
removeAttrs cli [ "tests" ]
// {
  passthru = removeAttrs cli.passthru [ "tests" ];
  meta = cli.meta // {
    description = "clan-core's clan command-line tool with the fleet's age package in place of the age it bundles; not nixpkgs' clan-cli";
  };
}
