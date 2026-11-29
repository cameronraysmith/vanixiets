set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list k3d

# Create local k3d cluster with OrbStack and bootstrap secrets
# Note: DNS configuration happens in deploy after Cilium CNI is ready
up:
    # The cluster config volume-mounts this host path at /manifests; k3d only warns
    # when it is absent, leaving the mount unusable for the rest of the run.
    @mkdir -p /tmp/k3d-manifests
    ctlptl apply -f "$({{ nix_stock }} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"
    @just k3d bootstrap-secrets

# Bootstrap secrets required before first deployment (idempotent)
# Supports both CI (SOPS_AGE_KEY env var) and local dev (file-based) workflows
# Body lives in modules/apps/cluster/k3d-bootstrap-secrets.{nix,sh}.
bootstrap-secrets *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-bootstrap-secrets -- {{ ARGS }}

# Configure CoreDNS to answer <name>.<a.b.c.d>.sslip.io in-cluster with a.b.c.d;
# only other sslip.io names are still forwarded to public DNS resolvers
# Body lives in modules/apps/cluster/k3d-configure-dns.{nix,sh}.
configure-dns *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-configure-dns -- {{ ARGS }}

# Delete local k3d cluster
down:
    ctlptl delete -f "$({{ nix_stock }} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"

# Show k3d cluster status
status:
    k3d cluster list

# Deploy to k3d cluster using staged deployment (foundation then infrastructure)
# This mirrors the kargo pattern of sequential helm --wait installs but declaratively.
# Foundation (CNI) must be ready before infrastructure pods can schedule.
deploy:
    #!/usr/bin/env bash
    set -euo pipefail

    echo "=== Stage 1: Foundation (CNI) ==="
    {{ nix_cmd }} run .#k8s-deploy-local-k3d-foundation -- --yes

    echo ""
    echo "Waiting for Cilium pods to be created..."
    sleep 5  # Brief delay for pods to be scheduled

    echo "Waiting for Cilium Agent to be ready..."
    kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-agent -n kube-system --timeout=300s

    echo "Waiting for Cilium Operator to be ready..."
    kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-operator -n kube-system --timeout=300s

    echo ""
    echo "=== Configure CoreDNS (requires CNI) ==="
    just k3d configure-dns

    echo ""
    echo "=== Stage 2: Infrastructure (CRDs) ==="
    # First pass: applies CRDs in prio-10, CRs may fail (CRDs not yet registered)
    {{ nix_cmd }} run .#k8s-deploy-local-k3d-infrastructure -- --yes || true

    echo ""
    echo "Waiting for CRDs to be established..."
    kubectl wait --for=condition=Established crd/sopssecrets.isindir.github.com --timeout=60s
    kubectl wait --for=condition=Established crd/appprojects.argoproj.io --timeout=60s
    kubectl wait --for=condition=Established crd/applications.argoproj.io --timeout=60s
    kubectl wait --for=condition=Established crd/applicationsets.argoproj.io --timeout=60s

    echo ""
    echo "=== Stage 2: Infrastructure (CRs) ==="
    # Second pass: CRDs are now registered, CRs will succeed
    {{ nix_cmd }} run .#k8s-deploy-local-k3d-infrastructure -- --yes

    echo ""
    echo "=== Deployment complete ==="
    kubectl get pods -A

# Full k3d workflow: create cluster, bootstrap secrets, deploy all layers
# Body lives in modules/apps/cluster/k3d-full.{nix,sh}; delegates back to
# the down, up and deploy recipes above.
full *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-full -- {{ ARGS }}

# Run all kubernetes tests (foundation + infrastructure)
test:
    chainsaw test kubernetes/tests/local-k3d/

# Run only foundation tests
test-foundation:
    chainsaw test kubernetes/tests/local-k3d/foundation/

# Run only infrastructure tests
test-infrastructure:
    chainsaw test kubernetes/tests/local-k3d/infrastructure/

# Run tests with coverage report showing tested vs deployed resources
# Respects NO_COLOR env var and auto-detects CI environments
# Body lives in modules/apps/cluster/k3d-test-coverage.{nix,sh};
# scripts/k3d-test-coverage.sh retained as a thin backward-compat shim.
test-coverage *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-test-coverage -- {{ ARGS }}

# Wait for kluctl-deployed foundation and infrastructure pods to be ready
# Body lives in modules/apps/cluster/k3d-wait-ready.{nix,sh}.
wait-ready *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-wait-ready -- {{ ARGS }}

# Wait for all ArgoCD Applications to reach Synced + Healthy status
# Body lives in modules/apps/cluster/k3d-wait-argocd-sync.{nix,sh}.
wait-argocd-sync *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-wait-argocd-sync -- {{ ARGS }}

# Full integration test: cluster creation, deployment, GitOps sync, and validation
# Alias for integration-ci so local and CI runs exercise one code path.
# Integration testing deliberately does not go through the private manifest repository:
# it needs no clone, no PAT, and no network.
integration *ARGS:
    @just k3d integration-ci {{ ARGS }}

# Full CI integration test: local manifests, cluster, GitOps sync, tests
# Uses file:///manifests instead of remote repo - no GitHub credentials needed
# The /tmp/k3d-manifests directory is volume-mounted into the cluster at /manifests
# Body lives in modules/apps/cluster/k3d-integration-ci.{nix,sh}.
integration-ci *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-integration-ci -- {{ ARGS }}
