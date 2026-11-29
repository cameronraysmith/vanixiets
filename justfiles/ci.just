set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list ci

# The credential (`gh auth token`, else sops GITHUB_TOKEN) is checked against the GitHub API
# first; `false` runs against the real repository and mutates it, after a typed confirmation.
# LOG_LEVEL set streams renovate's own log instead of the summary table.
# Usage: pkgs/by-name/renovate-preview/renovate_preview.py.
# Preview renovate's decisions: dry run by default, `just ci renovate false` is real.
renovate dry_run="true":
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#renovate-preview" -- run {{ dry_run }}

# Examples:
#   just ci release --help
#   just ci release info packages/docs
# just ci release packages/docs -- --dry-run
[doc('Run the release flake app with passthrough arguments (modules/apps/release/release.{nix,sh})')]
release *args:
    {{ nix_cmd }} run --no-warn-dirty .#release -- {{ args }}

[arg('dry_run', long='dry-run', value='-- --dry-run')]
[doc("Release a package with semantic-release; --dry-run runs semantic-release's own --dry-run with the production plugins, so GITHUB_TOKEN is still required. Releases otherwise run only in the release-packages effect on pushes to main, which calls the release flake app directly")]
release-package package dry_run="":
    nix run --accept-flake-config .#release -- packages/{{ package }} {{ dry_run }}

# Body lives in modules/apps/cluster/list-packages-json.{nix,sh}.
[doc('List packages in JSON format, as the release-packages effect enumerates them')]
list-packages-json *ARGS:
    @{{ nix_cmd }} run --no-warn-dirty .#list-packages-json -- {{ ARGS }}
