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

# Body lives in modules/apps/cluster/nixidy-build.{nix,sh}.
[doc('Build nixidy manifests for local-k3d environment (renders to ./result)')]
build *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-build -- {{ ARGS }}

# Show nixidy environment info
info:
    {{ nix_cmd }} run .#nixidy -- info .#local-k3d

# Body lives in modules/apps/cluster/nixidy-push.{nix,sh}.
[doc('Push rendered manifests to the local-k3d private repository, after nixidy build; LOCAL_K3D_REPO overrides the target path')]
[env('LOCAL_K3D_REPO', local_k3d_repo)]
push *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-push -- {{ ARGS }}

# Body lives in modules/apps/cluster/nixidy-sync.{nix,sh}.
[doc('Build and push manifests in one step')]
[env('LOCAL_K3D_REPO', local_k3d_repo)]
sync *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-sync -- {{ ARGS }}

# Body lives in modules/apps/cluster/nixidy-bootstrap.{nix,sh}.
[doc('Bootstrap the ArgoCD app-of-apps, handing the cluster from kluctl to ArgoCD; needs just k3d full done, the manifests pushed to local-k3d and ArgoCD credentials for that private repository')]
bootstrap *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#nixidy-bootstrap -- {{ ARGS }}
