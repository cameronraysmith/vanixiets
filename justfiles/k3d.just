set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list k3d

# Body lives in modules/apps/cluster/k3d-full.{nix,sh}.
[doc('Create local k3d cluster with OrbStack and bootstrap secrets; DNS is configured in deploy, after the Cilium CNI is ready')]
up:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-full -- up

# Body lives in modules/apps/cluster/k3d-bootstrap-secrets.{nix,sh}.
[doc('Bootstrap the secrets required before first deployment (idempotent), from SOPS_AGE_KEY, which must hold only the &k3d-local identity')]
bootstrap-secrets *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-bootstrap-secrets -- {{ ARGS }}

# Body lives in modules/apps/cluster/k3d-configure-dns.{nix,sh}.
[doc('Configure CoreDNS to answer <name>.<a.b.c.d>.sslip.io in-cluster with a.b.c.d, forwarding only other sslip.io names to public DNS resolvers')]
configure-dns *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-configure-dns -- {{ ARGS }}

# Body lives in modules/apps/cluster/k3d-full.{nix,sh}.
[doc('Delete local k3d cluster')]
down:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-full -- down

# Show k3d cluster status
status:
    k3d cluster list

# Body lives in modules/apps/cluster/k3d-full.{nix,sh}.
[doc('Deploy to the k3d cluster in stages: foundation (CNI) first, since infrastructure pods cannot schedule before it is ready, then infrastructure')]
deploy:
    {{ nix_cmd }} run --no-warn-dirty .#k3d-full -- deploy

# Body lives in modules/apps/cluster/k3d-full.{nix,sh}: down, up and deploy in order.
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
