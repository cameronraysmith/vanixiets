#!/usr/bin/env bash
# shellcheck shell=bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: k3d-full [down|up|deploy|--help]

With no subcommand, runs down (ignoring its failure), up and deploy in order.

  down    delete the local k3d cluster (ctlptl delete)
  up      create the cluster (ctlptl apply) and bootstrap its secrets; DNS is
          configured in deploy, after the Cilium CNI is ready
  deploy  deploy in stages: foundation (CNI) first, since infrastructure pods
          cannot schedule before it is ready, then CoreDNS, then
          infrastructure (CRDs, then CRs)

Must be invoked from a directory inside the vanixiets git worktree: the
cluster config and the deploy apps are evaluated from the flake there.
EOF
}

# Stock nix (runtimeInputs) builds the config ctlptl reads, so the cluster is
# what the fleet's Nix evaluates, never iets' classic mode.
cluster_config() {
  nix --accept-flake-config build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config
}

down() {
  local config
  config=$(cluster_config)
  ctlptl delete -f "$config"
}

up() {
  local config
  # The cluster config volume-mounts this host path at /manifests; k3d only warns
  # when it is absent, leaving the mount unusable for the rest of the run.
  mkdir -p /tmp/k3d-manifests
  config=$(cluster_config)
  ctlptl apply -f "$config"
  nix --accept-flake-config run --no-warn-dirty .#k3d-bootstrap-secrets
}

# This mirrors the kargo pattern of sequential helm --wait installs but declaratively.
deploy() {
  echo "=== Stage 1: Foundation (CNI) ==="
  nix --accept-flake-config run .#k8s-deploy-local-k3d-foundation -- --yes

  echo ""
  echo "Waiting for Cilium pods to be created..."
  sleep 5 # Brief delay for pods to be scheduled

  echo "Waiting for Cilium Agent to be ready..."
  kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-agent -n kube-system --timeout=300s

  echo "Waiting for Cilium Operator to be ready..."
  kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-operator -n kube-system --timeout=300s

  echo ""
  echo "=== Configure CoreDNS (requires CNI) ==="
  nix --accept-flake-config run --no-warn-dirty .#k3d-configure-dns

  echo ""
  echo "=== Stage 2: Infrastructure (CRDs) ==="
  # First pass: applies CRDs in prio-10, CRs may fail (CRDs not yet registered)
  nix --accept-flake-config run .#k8s-deploy-local-k3d-infrastructure -- --yes || true

  echo ""
  echo "Waiting for CRDs to be established..."
  kubectl wait --for=condition=Established crd/sopssecrets.isindir.github.com --timeout=60s
  kubectl wait --for=condition=Established crd/appprojects.argoproj.io --timeout=60s
  kubectl wait --for=condition=Established crd/applications.argoproj.io --timeout=60s
  kubectl wait --for=condition=Established crd/applicationsets.argoproj.io --timeout=60s

  echo ""
  echo "=== Stage 2: Infrastructure (CRs) ==="
  # Second pass: CRDs are now registered, CRs will succeed
  nix --accept-flake-config run .#k8s-deploy-local-k3d-infrastructure -- --yes

  echo ""
  echo "=== Deployment complete ==="
  kubectl get pods -A
}

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  "" | down | up | deploy) ;;
  *)
    usage >&2
    exit 2
    ;;
esac

repo_root=$(git rev-parse --show-toplevel 2>/dev/null || true)
if [[ -n "$repo_root" ]]; then
  cd "$repo_root"
fi

case "${1:-}" in
  "")
    down || true
    up
    deploy
    ;;
  *) "$1" ;;
esac
