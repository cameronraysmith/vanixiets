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

[doc('Preview Renovate and release packages: renovate, release, release-package, list-packages-json')]
[group('modules')]
mod ci 'justfiles/ci.just'

[doc('Read, edit and rotate the sops secrets: show, check, edit, get, run, validate, ghsecrets, update-all-keys, provision-bridge-key')]
[group('modules')]
mod secrets 'justfiles/secrets.just'

alias run-with-secrets := secrets::run

[doc('Keep the bun dependencies in step with Renovate: holds, repin-playwright, update-latest-stable, ...')]
[group('modules')]
mod bun 'justfiles/bun.just'

alias bun-repin-playwright := bun::repin-playwright

[doc('Build, test and deploy the documentation site and its diagrams: build, test, deploy-preview, topology-generate, ...')]
[group('modules')]
mod docs 'justfiles/docs.just'

alias docs-lint := docs::lint
alias docs-check := docs::check

[doc('Build the agent skills and context: install, relock, skills-index, marketplace, context, ...')]
[group('modules')]
mod agents 'justfiles/agents.just'

alias agents-install := agents::install
alias agents-relock := agents::relock
alias agents-skills-index := agents::skills-index
alias agents-marketplace := agents::marketplace
alias agents-marketplace-remote := agents::marketplace-remote
alias agents-context := agents::context

[doc('Activate and bootstrap hosts: darwin, os, home, update-ask, upgrade-cask, bootstrap, bootstrap-verify')]
[group('modules')]
mod host 'justfiles/host.just'

[doc('Build, check, update and measure the flake: check, check-quick, update-package, eval-identity, eval-cost, ...')]
[group('modules')]
mod nix 'justfiles/nix.just'

alias check := nix::check
alias eval-identity := nix::eval-identity
alias test-quick := nix::check-quick

# Default command when 'just' is run without arguments
default: help

# Display help
help:
    @printf "\nRun 'just -n <command>' to print what would be executed...\n\n"
    @just --list --unsorted
    @printf "\n...by running 'just <command>'.\n"
    @printf "This message is printed by 'just help' and just 'just'.\n"

## activation
# Unified activation commands using nh via flake apps
# All recipes accept nh flags: --dry (preview), --ask (confirm), --verbose

[doc('Auto-detect platform and activate current machine; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[group('activation')]
activate *FLAGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ "$(uname -s)" == "Darwin" ]]; then
        exec just host darwin "$(hostname -s)" {{ FLAGS }}
    elif [ -f /etc/NIXOS ]; then
        exec just host os "$(hostname)" {{ FLAGS }}
    else
        exec just host home "$USER" {{ FLAGS }}
    fi

## nix

# Lint nix files
[group('nix')]
lint:
    prek run --all-files

# --eval-workers 4 (local and magnetite lanes): reduces SQLite eval-cache contention (harmless but
#   noisy at default=ncpus); the pyrite lane lowers it, see remote below
# --skip-cached: derivations already present in the binary cache are not rebuilt
# Out-links are not created (nix-fast-build >= 2.0 only gc-roots builds for the duration of the run).
# nom=auto|on|off: selects the interactive renderer; off passes --no-nom (a historical name: since
#   nix-fast-build 2.0 it forces the non-interactive per-build log renderer rather than disabling
#   nix-output-monitor). auto picks off when stdout is not a TTY (e.g., piped to tee)
# push=off|on: on uploads built paths to the niks3 PUSH server (auth token resolved by the
#   niks3 client from ~/.config/niks3/auth-token); the PULL substituter cache.scientistexperience.net
#   is configured separately. push stays opt-in on every lane, including the remote one: pushing
#   every build would churn the cache with paths no other machine will consume, and whether a given
#   build is worth publishing is a human judgement. Forgetting to opt in is cheap to recover from --
#   the outputs stay in the store, so re-running with push=on pays only the upload.
# system="": defaults to builtins.currentSystem. When system is the native system the build runs
#   locally and results land in the local store; for any other system the build is routed with
#   --remote <host> --no-download, so the remote store is populated and the local store does
#   not become a staging area for another platform's closure. The remote lane also gets
#   --retries 2, because --remote opens one ssh connection per build and a dropped handshake
#   exits 255 and reds a check that names a package which is not at fault. Retries are scoped to
#   that lane on purpose: retrying local builds would hide a genuinely flaky check instead of
#   surfacing it. The underlying limit is magnetite's sshd MaxStartups, raised in its machine
#   config; these retries absorb the residue rather than substituting for that fix.
# remote=magnetite|pyrite: the host the remote lane uses; ignored when system is native, but
#   validated on every run so a typo fails before anything is evaluated.
#   magnetite -> --remote magnetite.zt --eval-workers 4
#   pyrite    -> --remote pyrite.zt --eval-workers 2 --eval-max-memory-size 2048, sized for a
#                15.5 GiB laptop that also runs the desktop and the omnigent workers
#   --remote runs the remote host's nix-eval-jobs over ssh: nix-fast-build ignores --nix-eval-jobs
#   on that lane and runs the bare name from the ssh user's PATH. Both hosts put an
#   evaluation-lock wrapper first on PATH (services.nixEvalLock): if nixbot or another evaluation
#   holds the host lock, this run waits, printing "nix-eval-jobs: waiting for the host evaluation
#   lock held by ..." every 30 s, instead of overlapping it. Two concurrent evaluations on
#   magnetite caused the OOMs in docs/notes/development/incidents/2026-10-01-magnetite-concurrent-eval-oom.md.
# Every lane evaluates with the evaluating host's nix-eval-jobs, which its memory in
#   flake.lib.hosts makes iets (bounded in workers and, on Linux, per-worker memory, with
#   nix-eval-jobs-stock beside it) or stock (modules/README.md, Evaluators). The local lane passes it
#   as --nix-eval-jobs because nix-fast-build puts stock nix-eval-jobs first on its own PATH. The
#   lane says which evaluator it used.
# Params are positional, so usage is: just check-fast auto on x86_64-linux pyrite
[doc("Build checks.<system> through nix-fast-build, skipping cached derivations; positional nom (auto|on|off), push (off|on: upload to niks3), system, remote. A non-native system evaluates and builds on remote, magnetite or pyrite (any other value fails first), waiting on that host's evaluation lock. nixbot builds checks.x86_64-linux and checks.aarch64-darwin directly: check-fast auto off x86_64-linux builds the same Linux set, and check-fast on a Mac the darwin set")]
[group('nix')]
check-fast nom="auto" push="off" system="" remote="magnetite":
    #!/usr/bin/env bash
    set -euo pipefail
    case "{{ remote }}" in
      magnetite) remotehostflags="--remote magnetite.zt --eval-workers 4" ;;
      pyrite)    remotehostflags="--remote pyrite.zt --eval-workers 2 --eval-max-memory-size 2048" ;;
      *) echo "remote must be magnetite|pyrite (got '{{ remote }}')" >&2; exit 1 ;;
    esac
    case "{{ nom }}" in
      auto) [ -t 1 ] && flag="" || flag="--no-nom" ;;
      on)   flag="" ;;
      off)  flag="--no-nom" ;;
      *) echo "nom must be auto|on|off" >&2; exit 1 ;;
    esac
    pushflag=""; [ "{{ push }}" = "on" ] && pushflag="--niks3-server https://niks3.scientistexperience.net"
    native=$(nix eval --impure --raw --expr 'builtins.currentSystem')
    system="{{ system }}"
    [ -n "$system" ] || system="$native"
    if [ "$system" = "$native" ]; then
      evaluator=$(command -v nix-eval-jobs)
      targetflags="--eval-workers 4 --nix-eval-jobs $evaluator"
      if command -v nix-eval-jobs-stock > /dev/null; then kind=iets; else kind=stock; fi
      echo "check-fast: evaluating locally with $kind ($evaluator)" >&2
    else
      targetflags="$remotehostflags --no-download --retries 2"
      echo "check-fast: evaluating on {{ remote }} with its nix-eval-jobs" >&2
    fi
    nix-fast-build $flag $pushflag $targetflags \
      --option accept-flake-config true \
      --skip-cached \
      --flake ".#checks.$system"

# The check set covers every nixos, darwin and home configuration.
# It evaluates with the nix-eval-jobs on PATH: iets where the host's memory qualifies (which
# refuses import-from-derivation unconditionally, so the verdict is the same, and caps workers and,
# on Linux, memory at the host's bound), stock elsewhere; on magnetite and pyrite behind the
# evaluation lock.
# Usage: just check-ifd                    (all three systems)
# just check-ifd "aarch64-darwin"
[doc("Evaluate every check of the given systems with import-from-derivation disallowed, as nixbot's CI does; nothing is built")]
[group('nix')]
check-ifd systems="x86_64-linux aarch64-linux aarch64-darwin" workers="4" mem="4096":
    #!/usr/bin/env bash
    set -euo pipefail
    evaluator=nix-eval-jobs
    if command -v nix-eval-jobs-stock > /dev/null; then kind=iets; else kind=stock; fi
    echo "check-ifd: evaluating with $kind ($(command -v "$evaluator"))" >&2
    out=$(mktemp); trap 'rm -f "$out"' EXIT
    failed=0
    for system in {{ systems }}; do
      status=0
      "$evaluator" \
        --flake ".#checks.$system" \
        --force-recurse \
        --workers {{ workers }} --max-memory-size {{ mem }} \
        --option allow-import-from-derivation false \
        --option eval-cache false \
        --option accept-flake-config true \
        > "$out" || status=$?
      if jq -e -s 'any(.[]; .error != null)' "$out" > /dev/null; then
        jq -r --arg s "$system" 'select(.error != null) | "checks.\($s).\(.attr): \(.error | split("\n") | map(select(test("error:"))) | last // "")"' "$out" >&2
        failed=1
      elif [ "$status" -ne 0 ]; then
        echo "checks.$system: $evaluator exited $status" >&2
        failed=1
      else
        echo "checks.$system: $(wc -l < "$out" | tr -d ' ') attributes evaluated with import-from-derivation disallowed"
      fi
    done
    exit "$failed"

# The cross-revision drvPath oracle: every nixos/darwin toplevel, every home activationPackage,
# checks.<systems> and vmTests.<vm-systems> at two commits, diffed; nothing is built. Unlike
# eval-identity it holds the evaluator fixed (stock nix) and varies the revision. Differences must
# be declared in `allow` (a change's drv-delta.txt; format in `nix run .#drv-diff -- --help`);
# the checks built from the whole flake source are allowed by modules/apps/drv-diff-base-allow.txt.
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
# Usage: just comment-gate @-
[doc('Judge the comments one jj change adds, as the commit hook judges a staged commit')]
[group('agents')]
comment-gate rev:
    #!/usr/bin/env bash
    set -euo pipefail
    head=$(jj --ignore-working-copy log -r '{{ rev }}' --no-graph -T 'commit_id ++ "\n"')
    case "$head" in
      "" | *$'\n'*) echo "comment-gate: {{ rev }} must name exactly one change" >&2; exit 2 ;;
    esac
    {{ nix_cmd }} run .#comment-gate -- --base "$head^" --head "$head"

# Running the app as of origin/main means other sessions' uncommitted files cannot
# break its evaluation (pkgs/by-name/vanixiets-publish/README.md).
# Usage: just publish <change> <bookmark> <title> [lead-file] [--hold] [--wait]
[doc('Publish a jj change as a pull request, with the publish app as of origin/main')]
[group('agents')]
[positional-arguments]
publish +args:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#publish" -- "$@"

# Usage: just rebuild-join [--no-restack] xsywxmsu
[doc("Restack a development join's chains onto main@origin and rebuild the join, with the app as of origin/main")]
[group('agents')]
[positional-arguments]
rebuild-join +args:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#rebuild-join" -- "$@"
