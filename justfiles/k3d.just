set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list k3d

[doc('Create local k3d cluster with OrbStack and bootstrap secrets; DNS is configured in deploy, after the Cilium CNI is ready')]
up:
    # The cluster config volume-mounts this host path at /manifests; k3d only warns
    # when it is absent, leaving the mount unusable for the rest of the run.
    @mkdir -p /tmp/k3d-manifests
    ctlptl apply -f "$({{ nix_stock }} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"
    @just k3d bootstrap-secrets

# Body lives in modules/apps/cluster/k3d-bootstrap-secrets.{nix,sh}.
[doc('Bootstrap the secrets required before first deployment (idempotent), from SOPS_AGE_KEY in CI or from files locally')]
bootstrap-secrets *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-bootstrap-secrets -- {{ ARGS }}

# Body lives in modules/apps/cluster/k3d-configure-dns.{nix,sh}.
[doc('Configure CoreDNS to answer <name>.<a.b.c.d>.sslip.io in-cluster with a.b.c.d, forwarding only other sslip.io names to public DNS resolvers')]
configure-dns *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-configure-dns -- {{ ARGS }}

# Delete local k3d cluster
down:
    ctlptl delete -f "$({{ nix_stock }} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"

# Show k3d cluster status
status:
    k3d cluster list

# This mirrors the kargo pattern of sequential helm --wait installs but declaratively.
[doc('Deploy to the k3d cluster in stages: foundation (CNI) first, since infrastructure pods cannot schedule before it is ready, then infrastructure')]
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

# Body lives in modules/apps/cluster/k3d-full.{nix,sh}; delegates back to
# the down, up and deploy recipes above.
[doc('Full k3d workflow: create cluster, bootstrap secrets, deploy all layers')]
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

# Respects NO_COLOR env var and auto-detects CI environments
# Body lives in modules/apps/cluster/k3d-test-coverage.{nix,sh};
# scripts/k3d-test-coverage.sh retained as a thin backward-compat shim.
[doc('Run tests with coverage report showing tested vs deployed resources')]
test-coverage *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-test-coverage -- {{ ARGS }}

# Body lives in modules/apps/cluster/k3d-wait-ready.{nix,sh}.
[doc('Wait for kluctl-deployed foundation and infrastructure pods to be ready')]
wait-ready *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-wait-ready -- {{ ARGS }}

# Body lives in modules/apps/cluster/k3d-wait-argocd-sync.{nix,sh}.
[doc('Wait for all ArgoCD Applications to reach Synced + Healthy status')]
wait-argocd-sync *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-wait-argocd-sync -- {{ ARGS }}

[doc('Full integration test: cluster creation, deployment, GitOps sync, and validation; runs integration-ci, so local and CI runs share one code path that needs no clone of the private manifest repository, no PAT and no network')]
integration *ARGS:
    @just k3d integration-ci {{ ARGS }}

# The /tmp/k3d-manifests directory is volume-mounted into the cluster at /manifests
# Body lives in modules/apps/cluster/k3d-integration-ci.{nix,sh}.
[doc('Full CI integration test from local manifests (file:///manifests, no GitHub credentials): cluster, GitOps sync, tests')]
integration-ci *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-integration-ci -- {{ ARGS }}
