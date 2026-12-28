set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list nix

# Preview uncached derivations for a machine (its class read from flake.lib.hosts)
[positional-arguments]
uncached-machine hostname:
    {{ nix_cmd }} run .#vanixiets-check -- uncached-machine "$@"

# List derivations that would be built (not cached) for a system configuration
[positional-arguments]
uncached config:
    {{ nix_cmd }} run .#vanixiets-check -- uncached "$@"

# Usage: just nix would-build
# just nix would-build --rev <commit> --system aarch64-darwin
# just nix would-build --no-hydra darwinConfigurations.stibnite.system
#
# pkgs/by-name/would-build holds the program and its README.md the rule. It lists the working copy's flake unless --rev names a commit.
# List what would really be built: the derivations no cache has that have a build step, longest first, with why and the last build's time; scripts, unpackings and downloads are only counted
[positional-arguments]
would-build *args:
    {{ nix_cmd }} run .#would-build -- "$@"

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
    {{ nix_cmd }} run .#vanixiets-check -- flake

# pkgs/by-name/home-package-names holds the program.
# Print the sorted package names of every home configuration for the current system (or SYSTEM's, given a builder that can realise them), from the working copy's flake, not origin/main, since the working copy is what it reports on; diff two runs to review a relocation
[positional-arguments]
home-package-names system="":
    {{ nix_cmd }} run .#home-package-names -- "$@"

# Stock nix-eval-jobs against iets over checks.<system> (modules/apps/nix-eval-jobs-identity.nix)
# and stock nix against iets' classic mode over every host system, home and the default devShell
# (modules/apps/nix-classic-identity.nix). Both apps are run from rev's commit, not from the
# working copy, and rev must be a local commit (fetch it first). In a jj checkout rev is required,
# since git's HEAD there is the working-copy commit's parent; a plain git clone defaults it to
# HEAD. The vanixiets-check driver comes from the current checkout and only resolves the commit
# and launches the two apps. evaluators=path runs the deployed evaluators from PATH instead of
# building them from rev. modules/lib/README.md (Evaluators) has the details; an iets bump is merged
# only after this passes.
# Usage: just nix eval-identity "aarch64-darwin" <rev> 2 path
# Run both iets identity oracles at one commit; any difference fails
[positional-arguments]
eval-identity systems="x86_64-linux aarch64-darwin" rev="" workers="2" evaluators="commit":
    {{ nix_stock }} run .#vanixiets-check -- identity "$@"

# Evaluation cost of one attribute at two commits with stock nix: an untimed warm-up per commit,
# then `runs` rounds of before, after in fresh processes with NIX_SHOW_STATS. The app writes every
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
#
# pkgs/by-name/update-package holds the program. It runs the working copy's flake, not origin/main, since it rewrites the working copy's packages.
# Update a package: realize-pin for a pinned package, its updateScript otherwise
[positional-arguments]
update-package package version="":
    {{ nix_cmd }} run .#update-package -- "$@"

# Run fast validation checks (fleet pins, home exports, secrets, terraform)
check-quick:
    {{ nix_cmd }} build --print-build-logs .#checks.x86_64-linux.structure-fleet .#checks.x86_64-linux.home-module-exports .#checks.x86_64-linux.secrets-encryption-integrity .#checks.x86_64-linux.terraform-validate

# modules/apps/classify-ready.nix holds the program; it evaluates the working copy's flake and reads the telemetry store on magnetite through obs-query.
# Print each check declared measured = false with its runs, medians, slowest run, the class its median gives and its testSizes entry's file:line
classify-ready:
    @{{ nix_cmd }} run --no-warn-dirty .#classify-ready

# Run integration tests (VM tests - Linux only): the VM test framework, then every machine booting
check-integration:
    {{ nix_cmd }} build .#checks.x86_64-linux.vm-test-framework --print-build-logs
    {{ nix_cmd }} build .#checks.x86_64-linux.vm-boot-all-machines --print-build-logs
