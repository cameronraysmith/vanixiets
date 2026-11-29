#!/usr/bin/env bash
# shellcheck shell=bash
# CI integration driver for the local-k3d cluster, consumed by .github/workflows/test-cluster.yaml's `integration` job.
#
# Env-var contract:
#   Transitively required (consumed by k3d-bootstrap-secrets, the leaf):
#     SOPS_AGE_KEY      age key body for sops-secrets-operator inside the
#                       ephemeral k3d cluster. Enforcement is deferred to
#                       the leaf script (k3d-bootstrap-secrets.sh) which
#                       accepts the env-or-file dual-branch; this wrapper
#                       does NOT add a top-level `${SOPS_AGE_KEY:?…}` guard
#                       so that local-dev runs using the file-branch
#                       ($HOME/.config/sops/age/keys.txt) remain usable.
#   No optional config: the manifest source is selected by building the
#   local-k3d-ci nixidy environment (see modules/nixidy.nix), not by an
#   environment variable.
#
#   Caller mechanisms:
#     - Local dev:      .envrc dotenv or file-branch ($HOME/.config/sops/...)
#     - GHA env:        job-level `env:` block populates SOPS_AGE_KEY from
#                       repo secrets (.github/workflows/test-cluster.yaml)
#
# NB: required-env guard via the `:?` idiom lives in the leaf
# k3d-bootstrap-secrets.sh; this file intentionally has no top-level
# `${SOPS_AGE_KEY:?…}` enforcement (the transitive contract is surfaced
# via k3d-bootstrap-secrets.sh's fail-fast behaviour when neither env nor
# file is present).
set -euo pipefail

case "${1:-}" in
  -h|--help)
    cat <<'EOF'
Usage: k3d-integration-ci [--help]

Phases:
  1. nixidy-build of the local-k3d-ci environment (file:///manifests)
  2. Stage /tmp/k3d-manifests as a fresh git repo (cluster volume mount target)
  3. k3d-full (ctlptl create + kluctl deploy)
  4. k3d-wait-ready (foundation + infra Ready)
  5. nixidy-bootstrap (app-of-apps sync via file:///manifests)
  6. k3d-wait-argocd-sync (all Applications Synced + Healthy)
  7. k3d-test-coverage (chainsaw tests + coverage report)

Must be invoked from a directory inside the vanixiets git worktree.
EOF
    exit 0
    ;;
esac

repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

echo "=== Phase 1: Build manifests with local repo URL ==="
nix --accept-flake-config run --no-warn-dirty .#nixidy-build -- local-k3d-ci

# A rendered Application pointing at the remote means the environment
# selection regressed and the run would silently test the remote repo
# against whatever credential happens to be valid, rather than the mount.
if grep -rq 'github.com/cameronraysmith/local-k3d' result/; then
  echo "Error: rendered manifests reference the remote repo; expected file:///manifests" >&2
  exit 1
fi

echo ""
echo "=== Phase 2: Prepare local git repo (before cluster for volume mount) ==="
# Ensure writable before cleanup (Nix store copies may be read-only)
chmod -R +w /tmp/k3d-manifests 2>/dev/null || true
rm -rf /tmp/k3d-manifests
mkdir -p /tmp/k3d-manifests
rsync -aL --delete --chmod=Du+w,Fu+w result/ /tmp/k3d-manifests/
(
  cd /tmp/k3d-manifests
  git init -b main
  git config user.email "ci@localhost"
  git config user.name "CI"
  git add .
  git commit -m "CI manifests"
)

echo ""
echo "=== Phase 3: Create cluster and deploy via kluctl ==="
nix --accept-flake-config run --no-warn-dirty .#k3d-full

echo ""
echo "=== Phase 4: Wait for infrastructure ready ==="
nix --accept-flake-config run --no-warn-dirty .#k3d-wait-ready

echo ""
echo "=== Phase 5: Bootstrap ArgoCD (syncs from file:///manifests) ==="
nix --accept-flake-config run --no-warn-dirty .#nixidy-bootstrap -- local-k3d-ci

echo ""
echo "=== Phase 6: Wait for ArgoCD sync ==="
nix --accept-flake-config run --no-warn-dirty .#k3d-wait-argocd-sync

echo ""
echo "=== Phase 7: Run integration tests ==="
nix --accept-flake-config run --no-warn-dirty .#k3d-test-coverage

echo ""
echo "=== CI integration complete ==="
