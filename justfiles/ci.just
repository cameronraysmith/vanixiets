set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list ci

# It uses no login. Without a token GitHub's tags and releases are not looked up; a file
# with a GitHub token adds them. It must be fine-grained, which is checked, and able to
# read public repositories only, which is not.
# LOG_LEVEL set streams renovate's own log instead of the summary table.
# Usage: pkgs/by-name/renovate-preview/renovate_preview.py.
[arg('token_file', long='token-file')]
[doc("Preview renovate's decisions on the working tree; writes nothing. --token-file FILE adds GitHub's tags and releases")]
renovate token_file="":
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#renovate-preview" -- run --token-file {{ quote(token_file) }}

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
