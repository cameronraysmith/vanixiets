#!/usr/bin/env bash
# shellcheck shell=bash
# Idempotent: reapplies cleanly and does not mutate the secret when the key has not changed.
#
# Env-var contract:
#   SOPS_AGE_KEY         (env, required) the private half of the reader key
#                        `&k3d-local` in .sops.yaml, the one reader of
#                        secrets/clusters/local held for the cluster
#   K3D_SOPS_RECIPIENT   set by the app's wrapper to readerKeys.k3d-local's
#                        recipient; the key is refused unless it is exactly
#                        one identity whose public half is that recipient
#
#   This is the ONLY flake app in modules/apps/ that intentionally consumes
#   SOPS_AGE_KEY directly. No effect or other app is permitted to expose
#   it. Rationale: the k3d bootstrap flow needs an age key INSIDE the
#   ephemeral cluster for sops-secrets-operator to decrypt SopsSecret CRs
#   at runtime — this is a load-bearing narrow exception.
#
#   No key file is read: a workstation's sops key file holds the person's
#   own identities, which read files the cluster has no business opening,
#   so only the `&k3d-local` identity ever enters the cluster.
#
#   Caller mechanisms:
#     - Local dev:    SOPS_AGE_KEY exported from the k3d-local identity kept
#                     in the person's Bitwarden vault
#     - GHA env:      `env:` block with SOPS_AGE_KEY from repo secrets in
#                     .github/workflows/test-cluster.yaml, reached through
#                     the transitive caller (k3d-integration-ci). The
#                     repository has no such secret, so the workflow stops here.
set -euo pipefail

case "${1:-}" in
  -h|--help)
    cat <<'EOF'
Usage: k3d-bootstrap-secrets [--help]

Creates the sops-secrets-operator namespace (if missing) and the
sops-age-key secret containing an age private key used to decrypt
SopsSecret CRs. Idempotent: subsequent invocations leave the secret
byte-identical. Requires kubectl context pointing at the live k3d
cluster.

Key source:
  SOPS_AGE_KEY   environment variable holding the &k3d-local identity of
                 .sops.yaml and nothing else, kept in the person's
                 Bitwarden vault. No key file is read.
EOF
    exit 0
    ;;
esac

: "${K3D_SOPS_RECIPIENT:?K3D_SOPS_RECIPIENT is set by the app wrapper; run this through nix run .#k3d-bootstrap-secrets}"

# Validate the key BEFORE any kubectl invocation so the failure surface
# points at the contract rather than an opaque kubectl/api error.
if [ -z "${SOPS_AGE_KEY:-}" ]; then
  echo "error: SOPS_AGE_KEY is not set" >&2
  echo "  set it to the &k3d-local identity (recipient ${K3D_SOPS_RECIPIENT}); no key file is read" >&2
  exit 1
fi

KEYFILE=$(mktemp)
trap 'rm -f "$KEYFILE"' EXIT
printf '%s\n' "${SOPS_AGE_KEY}" > "$KEYFILE"

# age-keygen's stderr is discarded because a parse error may quote the input.
if ! recipients=$(age-keygen -y "$KEYFILE" 2>/dev/null); then
  echo "error: SOPS_AGE_KEY is not an age identity" >&2
  exit 1
fi
if [ "$recipients" != "$K3D_SOPS_RECIPIENT" ]; then
  echo "error: SOPS_AGE_KEY must hold only the &k3d-local identity (recipient ${K3D_SOPS_RECIPIENT})" >&2
  echo "  its public halves are:" >&2
  printf '    %s\n' "$recipients" >&2
  exit 1
fi
echo "Using the &k3d-local identity from SOPS_AGE_KEY"

kubectl create namespace sops-secrets-operator \
  --dry-run=client -o yaml | kubectl apply -f -

kubectl create secret generic sops-age-key \
  --namespace=sops-secrets-operator \
  --from-file=age.key="$KEYFILE" \
  --dry-run=client -o yaml | kubectl apply -f -
