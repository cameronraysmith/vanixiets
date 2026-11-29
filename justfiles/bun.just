set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list bun

[doc('Regenerate bun.nix from bun.lock with the pinned bun2nix CLI; needs the devshell (bun2nix and treefmt on PATH), else run nix run .#regenerate-bun-nix')]
regenerate-nix:
    bun2nix --lock-file bun.lock --output-file bun.nix
    treefmt bun.nix

# update-latest-stable restores the playwright pins afterwards.
[doc('Bump every dependency in every workspace to latest stable, playwright included; hits the npm registry')]
bump-all:
    {{ nix_cmd }} run .#bun-deps -- bump

# Renovate runs it as a post-upgrade task after it moves the playwright-web-flake
# input.
[doc('Pin playwright and @playwright/test in packages/docs/package.json to the version of the playwright-web-flake input, so its browsers match; remediation for the e2e browser revision check')]
repin-playwright:
    {{ nix_cmd }} run .#bun-deps -- repin-playwright

# .github/renovate.json is the only source of the holds, so adding or lifting a
# rule there changes this output with no justfile edit.
[doc("Print Renovate's version holds from .github/renovate.json, one name<TAB>range row per matched package; prints nothing when no rule carries allowedVersions")]
holds:
    {{ nix_cmd }} run .#bun-deps -- holds

[doc("Verify every workspace package.json range still satisfies Renovate's holds; read-only, exits 1 after listing each violation")]
check-holds:
    {{ nix_cmd }} run .#bun-deps -- check-holds

[doc('Re-pin any range that breaks a Renovate hold down to the highest published version the hold allows, preserving the original range operator')]
repin-holds:
    {{ nix_cmd }} run .#bun-deps -- repin-holds

# Re-resolves any dep whose locked version no longer satisfies its package.json range.
[doc('Reconcile bun.lock with the current package.json files without touching node_modules')]
lockfile-reconcile:
    bun install --lockfile-only

# Preview outdated deps across all workspaces that update-latest-stable
# would bump. Excludes playwright, which moves only with Renovate's playwright
# group because its browsers come from the playwright-web-flake input.
# The "Latest" column maps to what --latest bumps; "Update" to plain bun update.
[doc('Preview the outdated dependencies across all workspaces that update-latest-stable would bump, playwright excluded')]
outdated:
    bun outdated --recursive '!playwright' '!@playwright/test'

# Playwright keeps its current pins (see outdated), and any dependency Renovate
# holds back through allowedVersions is restored to the newest version that hold
# permits.
[doc('Bump all non-playwright dependencies to latest stable, restore the Renovate holds, reconcile bun.lock and regenerate bun.nix')]
update-latest-stable:
    {{ nix_cmd }} run .#bun-deps -- update-latest-stable

# Resolve the JSON processor this repo actually provides. The default devshell
# ships jaq, not jq (modules/devshells/default.nix), so a recipe that hardcodes
# jq only works for operators who happen to carry jq in a user profile. Both
# accept the --arg/-r/@tsv subset used here and round-trip package.json
# byte-identically, so either is a correct backend.
[private]
_json-cmd:
    #!/usr/bin/env bash
    set -euo pipefail
    for candidate in jaq jq; do
      if command -v "${candidate}" >/dev/null 2>&1; then
        echo "${candidate}"
        exit 0
      fi
    done
    echo "error: neither jaq nor jq is on PATH; enter the devshell." >&2
    exit 1
