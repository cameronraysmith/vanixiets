set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list nix

# Preview uncached derivations for a machine (its class read from flake.lib.hosts)
uncached-machine hostname:
    #!/usr/bin/env bash
    set -euo pipefail
    class=$({{ nix_stock }} eval --raw .#lib.hosts --apply 'hosts: (hosts."{{ hostname }}" or { class = ""; }).class')
    case "$class" in
        darwin) exec just nix uncached "darwinConfigurations.{{ hostname }}.system" ;;
        nixos) exec just nix uncached "nixosConfigurations.{{ hostname }}.config.system.build.toplevel" ;;
        "") echo "unknown hostname: {{ hostname }} is not in flake.lib.hosts" >&2 ;;
        *) echo "{{ hostname }} is a $class host and has no system configuration" >&2 ;;
    esac
    {{ nix_stock }} eval --raw .#lib.hosts --apply 'hosts: builtins.concatStringsSep "" (map (class: "${class}: ${toString (builtins.filter (n: hosts.${n}.class == class) (builtins.attrNames hosts))}\n") [ "darwin" "nixos" ])' >&2
    exit 1

# List derivations that would be built (not cached) for a system configuration
uncached config:
    #!/usr/bin/env bash
    set -euo pipefail
    output=$(nix build ".#{{ config }}" --dry-run 2>&1)
    if ! echo "$output" | grep -q 'will be built'; then
        echo "all derivations cached"
    else
        echo "$output" | grep 'will be built'
        echo "$output" | grep '\.drv$' | sed 's|.*/[a-z0-9]*-||; s|\.drv$||'
    fi
    if echo "$output" | grep -q 'will be fetched'; then
        echo ""
        echo "$output" | grep 'will be fetched'
        echo "$output" | grep -A9999 'will be fetched' | tail -n+2 | sed 's|.*/[a-z0-9]*-||'
    fi

[doc('Print each named module a host or home composes, with its route and importing file (modules/lib/composition.nix), and for a home the systems it is built for')]
composition name:
    {{ nix_stock }} eval --raw .#lib.renderComposition --apply 'render: render "{{ name }}"'

# Print nix flake inputs and outputs
flake-info:
    {{ nix_cmd }} flake metadata
    {{ nix_cmd }} flake show --legacy --all-systems

# Manually enter dev shell
dev:
    {{ nix_cmd }} develop

# Remove build output link (no garbage collection)
clean:
    rm -f ./result

# Execute nix store garbage collection; --dry previews it
[arg("dry", long="dry", value="--dry")]
gc keep="5" keep_since="7d" dry="":
    nh clean all {{ dry }} -k {{ keep }} -K {{ keep_since }}

# Build nix flake
build profile:
    just lint
    just nix check
    {{ nix_cmd }} build --json --no-link --print-build-logs ".#{{ profile }}"

# Check nix flake
check:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Running nix flake check..."
    {{ nix_cmd }} flake check -L --show-trace

# Print the sorted package names of every home configuration for the current system (or SYSTEM's, given a builder that can realise them); diff two runs to review a relocation
home-package-names system="":
    #!/usr/bin/env bash
    set -euo pipefail
    system="{{ system }}"
    [ -n "$system" ] || system=$(nix eval --impure --raw --expr builtins.currentSystem)
    {{ nix_cmd }} eval --json .#lib.homePackageNames --apply "f: f \"$system\"" | jq --sort-keys .

# Stock nix-eval-jobs against iets over checks.<system> (modules/apps/nix-eval-jobs-identity.nix)
# and stock nix against iets' classic mode over every host system, home and the default devShell
# (modules/apps/nix-classic-identity.nix); rev defaults to HEAD. evaluators=path runs the
# deployed evaluators from PATH instead of building them from rev. modules/README.md
# (Evaluators) has the details; an iets bump is merged only after this passes.
# Usage: just nix eval-identity "aarch64-darwin" <rev> 2 path
# Run both iets identity oracles at one commit; any difference fails
eval-identity systems="x86_64-linux aarch64-darwin" rev="" workers="2" evaluators="commit":
    #!/usr/bin/env bash
    failed=0
    nix run --accept-flake-config .#nix-eval-jobs-identity -- {{ if rev == "" { "" } else { "--rev " + rev } }} --evaluators {{ evaluators }} --workers {{ workers }} {{ systems }} || failed=1
    nix run --accept-flake-config .#nix-classic-identity -- {{ if rev == "" { "" } else { "--rev " + rev } }} || failed=1
    exit "$failed"

# Evaluation cost of one attribute at two commits with stock nix: an untimed warm-up per commit,
# then `runs` rounds of before, after in fresh processes with NIX_SHOW_STATS; the app writes every
# run and its conditions to a .log and a .jsonl file. mode=drv evaluates <attr>.drvPath,
# mode=keys the attribute names of <attr>. Baselines: docs/notes/development/eval-cost-baselines.md.
# Pass a jj change by commit id: $(jj log -r <rev> --no-graph -T commit_id)
# Usage: just nix eval-cost darwinConfigurations.stibnite.config.system.build.toplevel <before> <after>
# just nix eval-cost checks.x86_64-linux <before> <after> 2 keys
[doc("Measure one attribute's evaluation cost at two commits with stock nix, alternating before and after in fresh processes; mode=drv evaluates <attr>.drvPath, mode=keys its attribute names")]
eval-cost attr before after runs="2" mode="drv":
    nix run --accept-flake-config .#eval-cost -- --attr '{{ attr }}' --before {{ before }} --after {{ after }} --runs {{ runs }} --mode {{ mode }}

# Verify system configuration builds after updates (run before activate)
verify:
    @./scripts/verify-system.sh

# Bisect nixpkgs commits to find which one broke the build (automatic mode)
bisect-nixpkgs:
    @./scripts/bisect-nixpkgs.sh auto

# Bisect nixpkgs commits (manual mode: start, step, status, reset)
bisect-nixpkgs-manual command="status":
    @./scripts/bisect-nixpkgs.sh {{ command }}

# Update nix flake
update:
    {{ nix_cmd }} flake update

# A package with pkgs/by-name/<package>/pin.json takes a version and is realized by realize-pin:
#   just nix update-package ic-wasm-bin 1.0.0
# Any other package takes no version and runs its updateScript, if it has one:
#   just nix update-package xsra
# Update a package: realize-pin for a pinned package, its updateScript otherwise
update-package package version="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -f "pkgs/by-name/{{ package }}/pin.json" ]; then
      if [ -z "{{ version }}" ]; then
        echo "{{ package }} is pinned by pkgs/by-name/{{ package }}/pin.json; name the version to realize:" >&2
        echo "  just nix update-package {{ package }} <version>" >&2
        echo "Renovate's pull request for this package (branch renovate/{{ package }}) or its Dependency Dashboard issue names the newest release." >&2
        exit 2
      fi
      {{ nix_cmd }} run .#realize-pin -- "{{ package }}" "{{ version }}"
    else
      if [ -n "{{ version }}" ]; then
        echo "{{ package }} has no pin.json; its updateScript chooses the version, so run: just nix update-package {{ package }}" >&2
        exit 2
      fi
      UPDATE_SCRIPT=$({{ nix_cmd }} build .#{{ package }}.updateScript --no-link --print-out-paths)
      echo "Running updateScript for {{ package }}..."
      $UPDATE_SCRIPT
    fi
    echo "Update complete. Review changes with: git diff"

# Run fast validation checks (fleet pins, home exports, secrets, terraform)
check-quick:
    {{ nix_cmd }} build .#checks.x86_64-linux.structure-fleet --print-build-logs
    {{ nix_cmd }} build .#checks.x86_64-linux.home-module-exports --print-build-logs
    {{ nix_cmd }} build .#checks.x86_64-linux.secrets-encryption-integrity --print-build-logs
    {{ nix_cmd }} build .#checks.x86_64-linux.terraform-validate --print-build-logs

# Run integration tests (VM tests - Linux only): the VM test framework, then every machine booting
check-integration:
    {{ nix_cmd }} build .#checks.x86_64-linux.vm-test-framework --print-build-logs
    {{ nix_cmd }} build .#checks.x86_64-linux.vm-boot-all-machines --print-build-logs
