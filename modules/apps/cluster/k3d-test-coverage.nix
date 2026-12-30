# k3d-test-coverage.nix - Run chainsaw integration tests and emit coverage report.
#
# The coverage-report logic is in modules/apps/cluster/k3d-test-coverage.sh.
{ ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      apps.k3d-test-coverage = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "k3d-test-coverage";
            runtimeInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.findutils
              pkgs.gawk
              pkgs.git
              config.packages.vanixiets-root
              pkgs.gnugrep
              pkgs.gnused
              pkgs.jq
              pkgs.kubectl
              pkgs.kyverno-chainsaw
              pkgs.libxml2 # xmllint
            ];
            text = builtins.readFile ./k3d-test-coverage.sh;
          }
        );
      };
    };
}
