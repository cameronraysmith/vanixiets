# justfile for vanixiets. Sections separated by ##; recipes documented with single # on the preceding line.

import 'justfiles/common.just'

[doc('Query the fleet telemetry store and Langfuse: promql, sql, langfuse')]
[group('modules')]
mod obs 'justfiles/obs.just'

[doc('Plan and apply the terranix cloud resources (Hetzner, GCP, Cloudflare; modules/terranix/): run, init, plan, apply, destroy')]
[group('modules')]
mod terraform 'justfiles/terraform.just'

[doc('Render and push the local-k3d GitOps manifests: build, info, push, sync, bootstrap')]
[group('modules')]
mod nixidy 'justfiles/nixidy.just'

[doc('Run the local k3d cluster and its integration tests: up, deploy, full, integration-ci, ...')]
[group('modules')]
mod k3d 'justfiles/k3d.just'

[doc('Test the NixOS clusters in virtual machines on this computer, a Mac or Linux with kvm: test, up')]
[group('modules')]
mod cluster 'justfiles/cluster.just'

[doc('Preview Renovate and release packages: renovate, release, release-package, list-packages-json')]
[group('modules')]
mod ci 'justfiles/ci.just'

[doc('Read, edit and rotate the sops secrets: show, check, edit, get, run, validate, ghsecrets, update-all-keys, provision-bridge-key')]
[group('modules')]
mod secrets 'justfiles/secrets.just'

[doc('Keep the bun dependencies in step with Renovate: holds, repin-playwright, update-latest-stable, ...')]
[group('modules')]
mod bun 'justfiles/bun.just'

[doc('Build, test and deploy the documentation site and its diagrams: build, test, deploy-preview, topology-generate, ...')]
[group('modules')]
mod docs 'justfiles/docs.just'

[doc('Build the agent skills and context: install, relock, skills-index, marketplace, context, ...')]
[group('modules')]
mod agents 'justfiles/agents.just'

[doc('Activate and bootstrap hosts: darwin, os, home, update-ask, repair, upgrade-cask, bootstrap, bootstrap-verify')]
[group('modules')]
mod host 'justfiles/host.just'

[doc('Build, check, update and measure the flake: check, check-quick, update-package, eval-identity, eval-cost, ...')]
[group('modules')]
mod nix 'justfiles/nix.just'

# Default command when 'just' is run without arguments
default: help

# Display help
help:
    @printf "\nRun 'just -n <command>' to print what would be executed...\n\n"
    @just --list --unsorted
    @printf "\n...by running 'just <command>'.\nThis message is printed by 'just help' and just 'just'.\n"

## activation
# Unified activation commands using nh via flake apps; pkgs/by-name/vanixiets-activate holds the program
# All recipes accept nh flags: --dry (preview), --ask (confirm), --verbose

[doc('Auto-detect platform and activate current machine; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[group('activation')]
[positional-arguments]
activate *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- auto "$@"

# Pushes the signed commit to deploy, with your own GitHub credentials.
# Usage: just release [<commit>] [--key HANDLE]    (pkgs/by-name/release-deploy/release_deploy.py)
[doc('Release a built main commit, by default the newest proposed one, to every host that follows releases, at once: print what it adds, ask for yes, and sign it with the plugged-in steering key; the app runs as of origin/main')]
[group('activation')]
[positional-arguments]
release *args:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#release-deploy" -- "$@"

## nix

# Lint nix files
[group('nix')]
lint:
    prek run --all-files

# Lanes, evaluators and flags: pkgs/by-name/vanixiets-check/vanixiets-check.sh (fast).
# Params are positional, so usage is: just check-fast auto on x86_64-linux pyrite
[doc("Build checks.<system> through nix-fast-build, skipping cached derivations; positional nom (auto|on|off), push (off|on: upload to niks3), system, remote. A non-native system evaluates and builds on remote, magnetite or pyrite (any other value fails first), waiting on that host's evaluation lock. nixbot builds checks.x86_64-linux and checks.aarch64-darwin directly: check-fast auto off x86_64-linux builds the same Linux set, and check-fast on a Mac the darwin set")]
[group('nix')]
[positional-arguments]
check-fast nom="auto" push="off" system="" remote="magnetite":
    {{ nix_cmd }} run .#vanixiets-check -- fast "$@"

# The check set covers every nixos, darwin and home configuration; the evaluator is the
# host's nix-eval-jobs (pkgs/by-name/vanixiets-check/vanixiets-check.sh, ifd).
# Usage: just check-ifd                    (every system the flake publishes checks for)
# just check-ifd "aarch64-darwin"
[doc("Evaluate every check of the given systems, or with systems empty of every system the flake publishes checks for, with import-from-derivation disallowed, as nixbot's CI does; nothing is built")]
[group('nix')]
[positional-arguments]
check-ifd systems="" workers="4" mem="4096":
    {{ nix_cmd }} run .#vanixiets-check -- ifd "$@"

# The cross-revision drvPath oracle: every nixos/darwin toplevel, every home activationPackage,
# checks.<systems> and vmTests.<vm-systems> at two commits, diffed; nothing is built. Unlike
# eval-identity it holds the evaluator fixed (stock nix) and varies the revision. Differences must
# be declared in `allow` (a change's drv-delta.txt; format in `nix run .#drv-diff -- --help`).
# The differences of the checks and runtime tests built from the whole flake source, or nearly
# all of it, are allowed by modules/apps/drv-diff-base-allow.txt instead.
# A system in `systems` the flake publishes no checks for at a commit (aarch64-linux, which the gate
# does not build) is dumped there as an empty map; homes and toplevels are dumped for every system.
# Each side is read from its commit only, so pass a jj change by commit id:
#   $(jj log -r <rev> --no-graph -T commit_id)
# Usage: just drv-diff <before> <after> [openspec/changes/<change>/drv-delta.txt]
[doc('Diff the drvPaths of every toplevel, home activationPackage, check and VM test between two commits with stock nix; every difference must be declared in allow')]
[group('nix')]
drv-diff before after allow="" systems="x86_64-linux aarch64-darwin" vm-systems="x86_64-linux aarch64-linux":
    nix run --accept-flake-config .#drv-diff -- --before {{ before }} --after {{ after }} {{ if allow == "" { "" } else { "--allow " + allow } }} --systems "{{ systems }}" --vm-systems "{{ vm-systems }}"

# Re-judge an earlier drv-diff run without evaluating anything: its recorded dumps against the
# current base allow-list and `allow`; the report goes to <dir>/report.<UTC> beside the original.
# Usage: just drv-diff-rejudge logs/drv-diff-<before12>-<after12>-<UTC> [openspec/changes/<change>/drv-delta.txt]
[doc('Re-judge a recorded drv-diff run against the current allow-lists without evaluating anything')]
[group('nix')]
drv-diff-rejudge dir allow="":
    nix run --accept-flake-config .#drv-diff -- --reuse {{ dir }} {{ if allow == "" { "" } else { "--allow " + allow } }}

## agents

# The revision resolves to its commit, which is compared with its first parent.
# The gate runs as of origin/main, so a change cannot weaken its own gate; try a
# change to the gate with `nix run .#comment-gate -- --rev <change>`.
# Usage: just comment-gate @-
[doc('Judge the comments one jj change adds, as the commit hook judges a staged commit, with the gate as of origin/main')]
[group('agents')]
[positional-arguments]
comment-gate rev:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#comment-gate" -- --rev "$1"

# Like comment-gate, it runs as of origin/main; try a change to the gate with
# `nix run .#prose-gate -- --rev <change>`.
# Usage: just prose-gate @-
[doc('Judge the Markdown and comment lines one jj change adds or edits for stock phrases and long sentences, with the gate as of origin/main')]
[group('agents')]
[positional-arguments]
prose-gate rev:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#prose-gate" -- --rev "$1"

# It takes a few minutes and is no gate.
# Usage: just prose-findings main > found.txt
[doc('Print every finding of the prose gate in the tree of a commit, and their number by area')]
[group('agents')]
[positional-arguments]
prose-findings commit:
    {{ nix_cmd }} run .#prose-findings -- "$1"

# Running the app as of origin/main means other sessions' uncommitted files cannot
# break its evaluation (pkgs/by-name/vanixiets-publish/README.md).
# Usage: just publish <change> <bookmark> <title> [lead-file] [--hold] [--wait]
[doc('Publish a jj change as a pull request, with the publish app as of origin/main')]
[group('agents')]
[positional-arguments]
publish +args:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#publish" -- "$@"

# Usage: just rebuild-join [--no-restack] xsywxmsu
[doc("Restack a development join's chains onto main@origin and rebuild the join, with the app as of origin/main")]
[group('agents')]
[positional-arguments]
rebuild-join +args:
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#rebuild-join" -- "$@"
