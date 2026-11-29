set working-directory := '..'

import 'common.just'

# Rendered manifests are pushed to a private repository per cluster: local-k3d's is
# github.com/cameronraysmith/local-k3d, checked out as a sibling of this worktree,
# which nixidy-push clones if it is not there yet. Keep the path in sync with nixidy-push.sh.
local_k3d_repo := env("LOCAL_K3D_REPO", parent_directory(justfile_directory()) / "local-k3d")

[default]
[private]
list:
    @just --list nixidy

# Build nixidy manifests for local-k3d environment (renders to ./result)
# Body lives in modules/apps/cluster/nixidy-build.{nix,sh}.
build *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-build -- {{ ARGS }}

# Show nixidy environment info
info:
    {{ nix_cmd }} run .#nixidy -- info .#local-k3d

# Push rendered manifests to local-k3d private repository
# Prerequisites: nixidy build must be run first, local-k3d repo must exist
# Body lives in modules/apps/cluster/nixidy-push.{nix,sh}.
# LOCAL_K3D_REPO env var overrides the default target path.
[env('LOCAL_K3D_REPO', local_k3d_repo)]
push *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-push -- {{ ARGS }}

# Build and push manifests in one step
# Body lives in modules/apps/cluster/nixidy-sync.{nix,sh}.
[env('LOCAL_K3D_REPO', local_k3d_repo)]
sync *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-sync -- {{ ARGS }}

# Bootstrap the ArgoCD app-of-apps, handing the cluster from kluctl to ArgoCD
# Prerequisites: just k3d full must complete, manifests must be pushed to local-k3d repo
# Note: ArgoCD needs credentials to access private repo (configure via argocd CLI or UI)
# Body lives in modules/apps/cluster/nixidy-bootstrap.{nix,sh}.
bootstrap *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-bootstrap -- {{ ARGS }}
