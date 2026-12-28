# k3d-integration-ci.nix - CI-variant full integration: file:///manifests + tests.
#
# Template bifurcation (writeShellApplication): PURE READFILE FORM.
# `text = builtins.readFile ./k3d-integration-ci.sh`: the sidecar is
# consumed verbatim, with no nix-eval-time string interpolation. This is the
# cluster-domain representative of the pure form and the canonical
# starting point when converting a cluster script.
#
# Choose PURE form when the sidecar needs no nix-eval-time path injection
# (all inputs come from env vars, CLI args, or runtimeInputs). Choose
# INTERPOLATION form (a nix-string text attribute that concatenates an
# eval-time preamble with builtins.readFile of the sidecar) only when
# you must inject a nix-computed store path or derivation outPath into
# the script preamble. For the canonical example of that form see
# `modules/apps/docs/deploy.nix`, which injects `builtin_payload`
# (config.packages.vanixiets-docs-payload) at eval time. Secret env vars are
# never injected via the nix preamble (per ADR-002 env-var contract);
# the caller provides them through sops exec-env, direnv dotenv, GHA
# env:, or the script modules/effects/vanixiets/registry.nix renders for a
# nixbot effect, which exports them from HERCULES_CI_SECRETS_JSON.
#
# Orchestrates the seven steps of the CI integration flow that
# `.github/workflows/test-cluster.yaml` invokes. Runs the sibling cluster
# flake apps (nixidy-build, k3d-full, k3d-wait-*, nixidy-bootstrap,
# k3d-test-coverage) with `nix run`, never `just`; the tools those apps leave
# to the caller (k3d, docker, chainsaw, …) come from the invoking dev shell's
# PATH (writeShellApplication prepends runtimeInputs to $PATH).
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
      apps.k3d-integration-ci = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "k3d-integration-ci";
            runtimeInputs = [
              pkgs.bash
              pkgs.coreutils
              pkgs.git
              config.packages.vanixiets-root
              pkgs.gnugrep
              pkgs.nix
              pkgs.rsync
            ];
            text = builtins.readFile ./k3d-integration-ci.sh;
          }
        );
      };
    };
}
