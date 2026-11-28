# justfile for vanixiets. Sections separated by ##; recipes documented with single # on the preceding line.

nix_cmd := "nix --accept-flake-config"
# For recipes whose result a cluster or a gate consumes: nix-stock where `nix` may be iets'
# classic mode (modules/lib/nix-classic.nix), nix elsewhere.
nix_stock := `command -v nix-stock || echo nix` + " --accept-flake-config"

# Default command when 'just' is run without arguments
default: help

# Display help
help:
  @printf "\nRun 'just -n <command>' to print what would be executed...\n\n"
  @just --list --unsorted
  @printf "\n...by running 'just <command>'.\n"
  @printf "This message is printed by 'just help' and just 'just'.\n"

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

## nix

# Check if a package is cached (substitutable) on the current locked nixpkgs rev
[group('nix')]
check-cached package:
    #!/usr/bin/env bash
    set -euo pipefail
    output=$(nix build "path:$(nix eval --raw .#inputs.nixpkgs)#{{package}}" --dry-run 2>&1)
    if [ -z "$output" ]; then
        echo "{{package}}: cached"
    else
        echo "$output"
    fi

# Preview uncached derivations for a machine (its class read from flake.lib.hosts)
[group('nix')]
check-uncached-machine hostname:
    #!/usr/bin/env bash
    set -euo pipefail
    class=$({{nix_stock}} eval --raw .#lib.hosts --apply 'hosts: (hosts."{{hostname}}" or { class = ""; }).class')
    case "$class" in
        darwin) exec just check-uncached "darwinConfigurations.{{hostname}}.system" ;;
        nixos) exec just check-uncached "nixosConfigurations.{{hostname}}.config.system.build.toplevel" ;;
        "") echo "unknown hostname: {{hostname}} is not in flake.lib.hosts" >&2 ;;
        *) echo "{{hostname}} is a $class host and has no system configuration" >&2 ;;
    esac
    {{nix_stock}} eval --raw .#lib.hosts --apply 'hosts: builtins.concatStringsSep "" (map (class: "${class}: ${toString (builtins.filter (n: hosts.${n}.class == class) (builtins.attrNames hosts))}\n") [ "darwin" "nixos" ])' >&2
    exit 1

# List derivations that would be built (not cached) for a system configuration
[group('nix')]
check-uncached config:
    #!/usr/bin/env bash
    set -euo pipefail
    output=$(nix build ".#{{config}}" --dry-run 2>&1)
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

# Print each named module a host or home composes, with its route and importing file
# (modules/lib/composition.nix); for a home, also the systems it is built for
[group('nix')]
composition name:
    {{nix_stock}} eval --raw .#lib.renderComposition --apply 'render: render "{{name}}"'

## activation
# Unified activation commands using nh via flake apps
# All recipes accept nh flags: --dry (preview), --ask (confirm), --verbose

# Auto-detect platform and activate current machine
[group('activation')]
activate *FLAGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ "$(uname -s)" == "Darwin" ]]; then
        exec just activate-darwin "$(hostname -s)" {{FLAGS}}
    elif [ -f /etc/NIXOS ]; then
        exec just activate-os "$(hostname)" {{FLAGS}}
    else
        exec just activate-home "$USER" {{FLAGS}}
    fi

# Activate darwin configuration
[group('activation')]
activate-darwin hostname *FLAGS:
    @echo "Activating darwin configuration for {{hostname}}..."
    @if [ -x /opt/homebrew/bin/brew ]; then /opt/homebrew/bin/brew update; fi
    {{nix_cmd}} run .#darwin -- {{hostname}} . {{FLAGS}}

# Upgrade one cask, including a `version :latest` cask such as wezterm@nightly (activation never upgrades)
[group('activation')]
upgrade-cask cask:
    /opt/homebrew/bin/brew update
    /opt/homebrew/bin/brew upgrade --cask --greedy {{cask}}

# Build a clan machine from origin/main, diff its closure against the running system, and update it only after
# a yes: clan has no confirmation step before activation, unlike `nh --ask` (pkgs/by-name/clan-update-ask).
# Usage: just clan-update-ask magnetite [clan machines update flags]
[group('activation')]
[positional-arguments]
clan-update-ask host *FLAGS:
    {{nix_cmd}} run "git+file://$PWD?rev=$(git rev-parse origin/main)#clan-update-ask" -- "$@"

# Activate NixOS configuration
[group('activation')]
activate-os hostname *FLAGS:
    @echo "Activating NixOS configuration for {{hostname}}..."
    {{nix_cmd}} run .#os -- {{hostname}} . {{FLAGS}}

# Activate home-manager configuration
[group('activation')]
activate-home username *FLAGS:
    @echo "Activating home-manager configuration for {{username}}..."
    {{nix_cmd}} run .#home -- {{username}} . {{FLAGS}}

# Print nix flake inputs and outputs
[group('nix')]
flake-info:
  {{nix_cmd}} flake metadata
  {{nix_cmd}} flake show --legacy --all-systems

# system="": which system the per-system attrsets (checks, packages, devShells, apps, formatter)
#   are listed for; defaults to builtins.currentSystem. Answering "what checks exist on
#   x86_64-linux" from a darwin machine otherwise requires hand-writing the eval. The `systems`
#   array below is separate and stays fixed: nixidyEnvs and legacyPackages are reported across
#   all three regardless.
# Enumerate flake output surface by category (all 20 top-level outputs)
[group('nix')]
nix-flake-io system="":
  #!/usr/bin/env bash
  set -euo pipefail
  sys="{{system}}"
  [ -n "$sys" ] || sys=$(nix eval --impure --raw --expr 'builtins.currentSystem')
  systems=(aarch64-darwin aarch64-linux x86_64-linux)

  # Per-system attrsets (members listed for the selected system)
  printf "## checks\n"
  nix eval ".#checks.${sys}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## packages\n"
  nix eval ".#packages.${sys}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## devShells\n"
  nix eval ".#devShells.${sys}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## apps\n"
  nix eval ".#apps.${sys}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## formatter\n"
  nix eval ".#formatter.${sys}.name" 2>/dev/null || echo "(empty)"

  # Top-level attrsets
  printf "\n## overlays\n"
  overlays_type=$(nix eval --raw .#overlays --apply 'x: builtins.typeOf x' 2>/dev/null || echo "missing")
  if [ "$overlays_type" = "set" ]; then
    nix eval .#overlays --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  elif [ "$overlays_type" = "list" ]; then
    overlays_len=$(nix eval --raw .#overlays --apply 'x: toString (builtins.length x)' 2>/dev/null || echo "?")
    echo "(list of ${overlays_len} items)"
  else
    echo "(empty)"
  fi

  printf "\n## nixpkgsOverlays\n"
  npo_type=$(nix eval --raw .#nixpkgsOverlays --apply 'x: builtins.typeOf x' 2>/dev/null || echo "missing")
  if [ "$npo_type" = "list" ]; then
    npo_len=$(nix eval --raw .#nixpkgsOverlays --apply 'x: toString (builtins.length x)' 2>/dev/null || echo "?")
    echo "(list of ${npo_len} items)"
  elif [ "$npo_type" = "set" ]; then
    nix eval .#nixpkgsOverlays --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  else
    echo "(empty)"
  fi

  printf "\n## nixosModules\n"
  nix eval .#nixosModules --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## darwinModules\n"
  nix eval .#darwinModules --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## nixosConfigurations\n"
  nix eval .#nixosConfigurations --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## darwinConfigurations\n"
  nix eval .#darwinConfigurations --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"

  # modules: deferred-module-composition namespace (one level of sub-namespaces)
  printf "\n## modules\n"
  if nix eval .#modules --apply builtins.attrNames --json 2>/dev/null >/tmp/.nix-flake-io-modules.$$; then
    for ns in $(jq -r '.[]' /tmp/.nix-flake-io-modules.$$); do
      printf "### modules.%s\n" "$ns"
      nix eval ".#modules.${ns}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
    done
    rm -f /tmp/.nix-flake-io-modules.$$
  else
    echo "(empty)"
  fi

  # homeConfigurations: flat <user>@<system> (vanixiets flat-tuple shape)
  printf "\n## homeConfigurations\n"
  if entries=$(nix eval ".#homeConfigurations" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]'); then
    if [ -n "$entries" ]; then
      while IFS= read -r e; do
        printf "%s\n" "$e"
      done <<< "$entries"
    fi
  fi

  # nixidyEnvs: per-system × env
  printf "\n## nixidyEnvs\n"
  for s in "${systems[@]}"; do
    if envs=$(nix eval ".#nixidyEnvs.${s}" --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]'); then
      if [ -n "$envs" ]; then
        while IFS= read -r e; do
          printf "%s.%s\n" "$s" "$e"
        done <<< "$envs"
      fi
    fi
  done

  # containerMatrix: top-level keys only (members are derivations/lists, not attrsets)
  printf "\n## containerMatrix\n"
  nix eval .#containerMatrix --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"

  # clan / clanInternals: clan-core composition attrsets; enumerate top-level keys
  printf "\n## clan\n"
  nix eval .#clan --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"
  printf "\n## clanInternals\n"
  nix eval .#clanInternals --apply builtins.attrNames --json 2>/dev/null | jq -r '.[]' || echo "(empty)"

  # Large re-exports: emit count only (enumerating members pollutes output)
  printf "\n## lib\n"
  lib_count=$(nix eval --raw .#lib --apply 'x: toString (builtins.length (builtins.attrNames x))' 2>/dev/null || echo "0")
  echo "(nixpkgs.lib re-export, ${lib_count} top-level attrs)"

  printf "\n## legacyPackages\n"
  for s in "${systems[@]}"; do
    if count=$(nix eval --raw ".#legacyPackages.${s}" --apply 'x: toString (builtins.length (builtins.attrNames x))' 2>/dev/null); then
      printf "%s: (nixpkgs re-export, %s top-level attrs)\n" "$s" "$count"
    fi
  done

  printf "\n## tests\n"
  tests_count=$(nix eval --raw .#tests --apply 'x: toString (builtins.length (builtins.attrNames x))' 2>/dev/null || echo "0")
  echo "(${tests_count} top-level test attrs)"

  printf "\n## inputs\n"
  nix flake metadata --json 2>/dev/null | jq -r '.locks.nodes | keys[] | select(. != "root")'

# Lint nix files
[group('nix')]
lint:
  prek run --all-files

# Manually enter dev shell
[group('nix')]
dev:
  {{nix_cmd}} develop

# Remove build output link (no garbage collection)
[group('nix')]
clean:
  rm -f ./result

# Preview nix store garbage collection (dry run)
[group('nix')]
gc-dry keep="5" keep_since="7d":
  #!/usr/bin/env bash
  set -euo pipefail
  nh clean all -n -k {{keep}} -K {{keep_since}}
  echo ""
  echo "This was a dry run. To execute garbage collection:"
  echo "  just gc {{keep}} {{keep_since}}"
  echo "  nh clean all -k {{keep}} -K {{keep_since}}"

# Execute nix store garbage collection
[group('nix')]
gc keep="5" keep_since="7d":
  nh clean all -k {{keep}} -K {{keep_since}}

# Build nix flake
[group('nix')]
build profile: lint check
  {{nix_cmd}} build --json --no-link --print-build-logs ".#{{ profile }}"

# Build an experimental debug package with nom (isolated from nixpkgs/CI builds)
[group('nix')]
debug-build package:
  nom build '.#debug.{{ package }}'

# List all available debug packages
[group('nix')]
debug-list:
  @echo "Available debug packages:"
  @{{nix_cmd}} eval .#debug --apply 'builtins.attrNames' --json | jq -r '.[]' | sort

# Check nix flake
[group('nix')]
check:
  #!/usr/bin/env bash
  set -euo pipefail
  echo "Running nix flake check..."
  {{nix_cmd}} flake check -L --show-trace

# Print the sorted package names of every home configuration for the current system (or SYSTEM's, given a builder that can realise them); diff two runs to review a relocation
[group('nix')]
home-package-names system="":
  #!/usr/bin/env bash
  set -euo pipefail
  system="{{system}}"
  [ -n "$system" ] || system=$(nix eval --impure --raw --expr builtins.currentSystem)
  {{nix_cmd}} eval --json .#lib.homePackageNames --apply "f: f \"$system\"" | jq --sort-keys .

# Validate flake checks via nix-fast-build (failure isolation, parallel eval+build, built-in log renderer)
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
[group('nix')]
check-fast nom="auto" push="off" system="" remote="magnetite":
  #!/usr/bin/env bash
  set -euo pipefail
  case "{{remote}}" in
    magnetite) remotehostflags="--remote magnetite.zt --eval-workers 4" ;;
    pyrite)    remotehostflags="--remote pyrite.zt --eval-workers 2 --eval-max-memory-size 2048" ;;
    *) echo "remote must be magnetite|pyrite (got '{{remote}}')" >&2; exit 1 ;;
  esac
  case "{{nom}}" in
    auto) [ -t 1 ] && flag="" || flag="--no-nom" ;;
    on)   flag="" ;;
    off)  flag="--no-nom" ;;
    *) echo "nom must be auto|on|off" >&2; exit 1 ;;
  esac
  pushflag=""; [ "{{push}}" = "on" ] && pushflag="--niks3-server https://niks3.scientistexperience.net"
  native=$(nix eval --impure --raw --expr 'builtins.currentSystem')
  system="{{system}}"
  [ -n "$system" ] || system="$native"
  if [ "$system" = "$native" ]; then
    evaluator=$(command -v nix-eval-jobs)
    targetflags="--eval-workers 4 --nix-eval-jobs $evaluator"
    if command -v nix-eval-jobs-stock > /dev/null; then kind=iets; else kind=stock; fi
    echo "check-fast: evaluating locally with $kind ($evaluator)" >&2
  else
    targetflags="$remotehostflags --no-download --retries 2"
    echo "check-fast: evaluating on {{remote}} with its nix-eval-jobs" >&2
  fi
  nix-fast-build $flag $pushflag $targetflags \
    --option accept-flake-config true \
    --skip-cached \
    --flake ".#checks.$system"

# Evaluate every check (including all nixos, darwin and home configurations) with
# import-from-derivation disallowed, as nixbot's CI does; nothing is built.
# It evaluates with the nix-eval-jobs on PATH: iets where the host's memory qualifies (which
# refuses import-from-derivation unconditionally, so the verdict is the same, and caps workers and,
# on Linux, memory at the host's bound), stock elsewhere; on magnetite and pyrite behind the
# evaluation lock.
# Usage: just check-ifd                    (all three systems)
#        just check-ifd "aarch64-darwin"
[group('nix')]
check-ifd systems="x86_64-linux aarch64-linux aarch64-darwin" workers="4" mem="4096":
  #!/usr/bin/env bash
  set -euo pipefail
  evaluator=nix-eval-jobs
  if command -v nix-eval-jobs-stock > /dev/null; then kind=iets; else kind=stock; fi
  echo "check-ifd: evaluating with $kind ($(command -v "$evaluator"))" >&2
  out=$(mktemp); trap 'rm -f "$out"' EXIT
  failed=0
  for system in {{systems}}; do
    status=0
    "$evaluator" \
      --flake ".#checks.$system" \
      --force-recurse \
      --workers {{workers}} --max-memory-size {{mem}} \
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

# The iets identity oracles, both at one commit (rev defaults to HEAD); any difference fails.
# 1. Stock nix-eval-jobs against iets attribute by attribute over checks.<system>: same
#    attribute names, drvPaths, systems and outputs, failing in both or neither. By default
#    both evaluators are the ones this host's configuration has at rev, built with stock nix,
#    so an iets bump runs the iets its lock pins; evaluators=path runs the host's deployed
#    nix-eval-jobs (iets) and nix-eval-jobs-stock from PATH instead. Either way they are the
#    host's lock-wrapped names on a locked host, so both queue on the evaluation lock; a host
#    without iets refuses.
# 2. Stock nix against iets' classic mode (flake.lib.nixClassic) over every host system, every
#    home activationPackage and this system's default devShell: drvPath and whole .drv
#    closure, with both evaluation times.
# An iets input bump is merged only after it passes, its result named in the pull request;
# run it too before widening where iets evaluates.
# Usage: just eval-identity                          (x86_64-linux and aarch64-darwin)
#        just eval-identity "aarch64-darwin" <rev> 2
#        just eval-identity "aarch64-darwin" <rev> 2 path
[group('nix')]
eval-identity systems="x86_64-linux aarch64-darwin" rev="" workers="2" evaluators="commit":
  #!/usr/bin/env bash
  failed=0
  nix run --accept-flake-config .#nix-eval-jobs-identity -- {{ if rev == "" { "" } else { "--rev " + rev } }} --evaluators {{evaluators}} --workers {{workers}} {{systems}} || failed=1
  nix run --accept-flake-config .#nix-classic-identity -- {{ if rev == "" { "" } else { "--rev " + rev } }} || failed=1
  exit "$failed"

# The cross-revision drvPath oracle: every nixos/darwin toplevel, every home activationPackage,
# checks.<systems> and vmTests.<vm-systems> at two commits, diffed; nothing is built. Unlike
# eval-identity it holds the evaluator fixed (stock nix) and varies the revision. Differences must
# be declared in `allow` (a change's drv-delta.txt; format in `nix run .#drv-diff -- --help`);
# the checks built from the whole flake source are allowed by modules/apps/drv-diff-base-allow.txt.
# Each side is read from its commit only, so pass a jj change by commit id:
#   $(jj log -r <rev> --no-graph -T commit_id)
# Usage: just drv-diff <before> <after> [openspec/changes/<change>/drv-delta.txt]
[group('nix')]
drv-diff before after allow="" systems="x86_64-linux aarch64-darwin" vm-systems="x86_64-linux aarch64-linux":
  nix run --accept-flake-config .#drv-diff -- --before {{before}} --after {{after}} {{ if allow == "" { "" } else { "--allow " + allow } }} --systems "{{systems}}" --vm-systems "{{vm-systems}}"

# Re-judge an earlier drv-diff run without evaluating anything: its recorded dumps against the
# current base allow-list and `allow`; the report goes to <dir>/report.<UTC> beside the original.
# Usage: just drv-diff-rejudge logs/drv-diff-<before12>-<after12>-<UTC> [openspec/changes/<change>/drv-delta.txt]
[group('nix')]
drv-diff-rejudge dir allow="":
  nix run --accept-flake-config .#drv-diff -- --reuse {{dir}} {{ if allow == "" { "" } else { "--allow " + allow } }}

# Evaluation cost of one attribute at two commits with stock nix: an untimed warm-up per commit,
# then `runs` rounds of before, after in fresh processes with NIX_SHOW_STATS; every run and its
# conditions go to logs/eval-cost-<label>-<UTC>.{log,jsonl}. mode=drv evaluates <attr>.drvPath,
# mode=keys the attribute names of <attr>. Baselines: docs/notes/development/eval-cost-baselines.md.
# Pass a jj change by commit id: $(jj log -r <rev> --no-graph -T commit_id)
# Usage: just eval-cost darwinConfigurations.stibnite.config.system.build.toplevel <before> <after>
#        just eval-cost checks.x86_64-linux <before> <after> 2 keys
[group('nix')]
eval-cost attr before after runs="2" mode="drv":
  nix run --accept-flake-config .#eval-cost -- --attr '{{attr}}' --before {{before}} --after {{after}} --runs {{runs}} --mode {{mode}}

# Verify system configuration builds after updates (run before activate)
[group('nix')]
verify:
  @./scripts/verify-system.sh

# Bisect nixpkgs commits to find which one broke the build (automatic mode)
[group('nix')]
bisect-nixpkgs:
  @./scripts/bisect-nixpkgs.sh auto

# Bisect nixpkgs commits (manual mode: start, step, status, reset)
[group('nix')]
bisect-nixpkgs-manual command="status":
  @./scripts/bisect-nixpkgs.sh {{ command }}

# Shell with bootstrap dependencies
[group('nix')]
bootstrap-shell:
  nix \
  --extra-experimental-features "nix-command flakes" \
  shell \
  "nixpkgs#git" \
  "nixpkgs#just"

# Idempotent post-nix bootstrap: install direnv if missing, report status
# Body lives in modules/apps/bootstrap/bootstrap.{nix,sh}.
# Chicken-and-egg: for first-contact nix install, use `make bootstrap`.
[group('bootstrap')]
bootstrap *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#bootstrap -- {{ARGS}}

# Verify host nix/flakes/direnv/flake-metadata (mirror of `make verify`)
# Body lives in modules/apps/bootstrap/verify.{nix,sh}.
[group('bootstrap')]
bootstrap-verify *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#verify -- {{ARGS}}

# Bootstrap build home-manager with flake
[group('nix-home-manager')]
home-manager-bootstrap-build profile="aarch64-linux":
  nix \
  --extra-experimental-features "nix-command flakes" \
  run home-manager -- build \
  --extra-experimental-features "nix-command flakes" \
  --flake ".#{{ profile }}" \
  --show-trace \
  --print-build-logs

# Bootstrap switch home-manager with flake
[group('nix-home-manager')]
home-manager-bootstrap-switch profile="aarch64-linux":
  nix \
  --extra-experimental-features "nix-command flakes" \
  run home-manager -- switch \
  --extra-experimental-features "nix-command flakes" \
  --flake ".#{{ profile }}" \
  --show-trace \
  --print-build-logs

# Build home-manager with flake
[group('nix-home-manager')]
home-manager-build profile="aarch64-linux":
  home-manager build --flake ".#{{ profile }}"

# Switch home-manager with flake
[group('nix-home-manager')]
home-manager-switch profile="aarch64-linux":
  home-manager switch --flake ".#{{ profile }}"

# Bootstrap nix-darwin with flake
[group('nix-darwin')]
darwin-bootstrap profile="aarch64":
  {{nix_cmd}} run nix-darwin -- switch --flake ".#{{ profile }}"

# Build darwin from flake
[group('nix-darwin')]
darwin-build profile="aarch64":
  just build "darwinConfigurations.{{ profile }}.config.system.build.toplevel"

# Test darwin from flake
[group('nix-darwin')]
darwin-test profile="aarch64":
  darwin-rebuild check --flake ".#{{ profile }}"

# Bootstrap nixos
[group('nixos')]
nixos-bootstrap destination username publickey:
  ssh \
  -o PubkeyAuthentication=no \
  -o UserKnownHostsFile=/dev/null \
  -o StrictHostKeyChecking=no \
  {{destination}} " \
      parted /dev/nvme0n1 -- mklabel gpt; \
      parted /dev/nvme0n1 -- mkpart primary 512MiB -8GiB; \
      parted /dev/nvme0n1 -- mkpart primary linux-swap -8GiB 100\%; \
      parted /dev/nvme0n1 -- mkpart ESP fat32 1MiB 512MiB; \
      parted /dev/nvme0n1 -- set 3 esp on; \
      sleep 1; \
      mkfs.ext4 -L nixos /dev/nvme0n1p1; \
      mkswap -L swap /dev/nvme0n1p2; \
      mkfs.fat -F 32 -n boot /dev/nvme0n1p3; \
      sleep 1; \
      mount /dev/disk/by-label/nixos /mnt; \
      mkdir -p /mnt/boot; \
      mount /dev/disk/by-label/boot /mnt/boot; \
      nixos-generate-config --root /mnt; \
      sed --in-place '/system\.stateVersion = .*/a \
          nix.extraOptions = \"experimental-features = nix-command flakes\";\n \
          security.sudo.enable = true;\n \
          security.sudo.wheelNeedsPassword = false;\n \
          services.openssh.enable = true;\n \
          services.openssh.settings.PasswordAuthentication = false;\n \
          services.openssh.settings.PermitRootLogin = \"no\";\n \
          users.mutableUsers = false;\n \
          users.users.{{username}}.extraGroups = [ \"wheel\" ];\n \
          users.users.{{username}}.initialPassword = \"{{username}}\";\n \
          users.users.{{username}}.home = \"/home/{{username}}\";\n \
          users.users.{{username}}.isNormalUser = true;\n \
          users.users.{{username}}.openssh.authorizedKeys.keys = [ \"{{publickey}}\" ];\n \
      ' /mnt/etc/nixos/configuration.nix; \
      nixos-install --no-root-passwd; \
      reboot;"

# Copy flake to VM
[group('nixos')]
nixos-vm-sync user destination:
  rsync -avz \
  --exclude='.direnv' \
  --exclude='result' \
  . \
  {{ user }}@{{ destination }}:~/vanixiets

# Build nixos from flake
[group('nixos')]
nixos-build profile="aarch64":
  just build "nixosConfigurations.{{ profile }}.config.system.build.toplevel"

# Test nixos from flake
[group('nixos')]
nixos-test profile="aarch64":
  nixos-rebuild test --flake ".#{{ profile }}"

# Update nix flake
[group('nix')]
update:
  {{nix_cmd}} flake update

# A package with pkgs/by-name/<package>/pin.json takes a version and is realized by realize-pin:
#   just update-package ic-wasm-bin 1.0.0
# Any other package takes no version and runs its updateScript, if it has one:
#   just update-package xsra
# Update a package: realize-pin for a pinned package, its updateScript otherwise
[group('nix')]
update-package package version="":
  #!/usr/bin/env bash
  set -euo pipefail
  if [ -f "pkgs/by-name/{{ package }}/pin.json" ]; then
    if [ -z "{{ version }}" ]; then
      echo "{{ package }} is pinned by pkgs/by-name/{{ package }}/pin.json; name the version to realize:" >&2
      echo "  just update-package {{ package }} <version>" >&2
      echo "Renovate's pull request for this package (branch renovate/{{ package }}) or its Dependency Dashboard issue names the newest release." >&2
      exit 2
    fi
    {{nix_cmd}} run .#realize-pin -- "{{ package }}" "{{ version }}"
  else
    if [ -n "{{ version }}" ]; then
      echo "{{ package }} has no pin.json; its updateScript chooses the version, so run: just update-package {{ package }}" >&2
      exit 2
    fi
    UPDATE_SCRIPT=$({{nix_cmd}} build .#{{ package }}.updateScript --no-link --print-out-paths)
    echo "Running updateScript for {{ package }}..."
    $UPDATE_SCRIPT
  fi
  echo "Update complete. Review changes with: git diff"

## bun

# Regenerate bun.nix from bun.lock using the pinned bun2nix CLI
# Assumes the devshell (bun2nix + treefmt on PATH); for a non-devshell
# invocation use `nix run .#regenerate-bun-nix` instead.
[group('bun')]
regenerate-bun-nix:
  bun2nix --lock-file bun.lock --output-file bun.nix
  treefmt bun.nix

# Bulk-bump every dep in every workspace to latest stable (playwright included;
# its pins are restored by the composite flow). Hits the npm registry.
[group('bun')]
bun-bump-all:
  #!/usr/bin/env bash
  set -euo pipefail
  echo "Bumping workspace root..."
  bun update --latest
  echo "Bumping packages/docs..."
  (cd packages/docs && bun update --latest)

# Overwrite playwright + @playwright/test in packages/docs/package.json with the
# exact version of the playwright-web-flake flake input, whose browsers then
# match by construction. Remediation for the e2e browser revision check.
[group('bun')]
bun-repin-playwright:
  #!/usr/bin/env bash
  set -euo pipefail
  FLAKE_PW=$(nix eval --raw --inputs-from . "playwright-web-flake#packages.$(nix eval --impure --raw --expr builtins.currentSystem).playwright-driver.version")
  pkg=packages/docs/package.json
  tmp=$(mktemp)
  jq --arg v "$FLAKE_PW" '
    .devDependencies["playwright"] = $v |
    .devDependencies["@playwright/test"] = $v
  ' "$pkg" > "$tmp"
  mv "$tmp" "$pkg"
  echo "Re-pinned playwright + @playwright/test to $FLAKE_PW in $pkg"

# Print Renovate's version holds, derived from .github/renovate.json: every
# packageRule carrying allowedVersions, expanded to one `name<TAB>range` row per
# matched package name (matchPackageNames and matchDepNames, glob patterns left
# intact). .github/renovate.json is the single source of truth and no hold is
# ever restated here, so adding or lifting a rule there changes this output with
# no justfile edit. Prints nothing when no rule carries allowedVersions.
[group('bun')]
bun-holds:
  #!/usr/bin/env bash
  set -euo pipefail
  json="$(just _json-cmd)"
  "${json}" -r '
    .packageRules[]
    | select(has("allowedVersions"))
    | .allowedVersions as $range
    | ((.matchPackageNames // []) + (.matchDepNames // []))[]
    | [., $range]
    | @tsv
  ' .github/renovate.json

# Enforce (mode=repin) or verify (mode=check) the derived holds against every
# workspace package.json. `bun update --latest` has no package-name exclusion --
# -F/--filter selects workspaces, and `--latest` is rejected outright when
# combined with a version spec -- so the bump cannot be prevented at the source.
# This mirrors how the composite restores the playwright pins:
# let the bulk bump overshoot, then restore the constrained ranges before the
# lockfile is reconciled, so no broken lockfile is ever produced.
[private]
_bun-hold-scan mode:
  #!/usr/bin/env bash
  set -euo pipefail
  json="$(just _json-cmd)"
  violations=0
  # Materialised rather than piped: a `done < <(just bun-holds)` process
  # substitution swallows a non-zero exit, so a malformed renovate.json would
  # yield an empty hold list and this guard would report success having checked
  # nothing. Redirecting into a file keeps that failure fatal under set -e.
  holds="$(mktemp -t renovate-holds.XXXXXX)"
  just bun-holds > "${holds}"
  while IFS=$'\t' read -r pattern range; do
    [ -n "${pattern:-}" ] || continue
    case "${range}" in
      /*|!/*)
        echo "error: ${pattern} carries a regex allowedVersions (${range})." >&2
        echo "       Renovate honours it; this guard only reads semver ranges." >&2
        exit 1
        ;;
    esac
    for pkg in package.json packages/docs/package.json; do
      [ -f "${pkg}" ] || continue
      for section in dependencies devDependencies peerDependencies optionalDependencies; do
        while IFS=$'\t' read -r name current; do
          [ -n "${name:-}" ] || continue
          case "${name}" in
            ${pattern}) ;;
            *) continue ;;
          esac
          version="$(printf '%s' "${current}" | sed 's/^[^0-9]*//')"
          prefix="$(printf '%s' "${current}" | sed 's/[0-9].*$//')"
          [ -n "${version}" ] || continue
          if bun -e 'process.exit(Bun.semver.satisfies(process.argv[1], process.argv[2]) ? 0 : 1)' \
            "${version}" "${range}"; then
            continue
          fi
          violations=$((violations + 1))
          echo "HOLD VIOLATED: ${name} ${current} in ${pkg} (${section}); Renovate allows ${range}" >&2
          [ "{{mode}}" = "repin" ] || continue
          max="$(bun info "${name}" versions --json 2>/dev/null | bun -e '
            const versions = JSON.parse(await Bun.stdin.text());
            const range = process.argv[1];
            const allowed = versions.filter((v) => !v.includes("-") && Bun.semver.satisfies(v, range));
            allowed.sort(Bun.semver.order);
            console.log(allowed.at(-1) ?? "");
          ' "${range}")"
          if [ -z "${max}" ]; then
            echo "error: no published ${name} version satisfies ${range}." >&2
            exit 1
          fi
          tmp="$(mktemp)"
          "${json}" --arg s "${section}" --arg n "${name}" --arg v "${prefix}${max}" \
            '.[$s][$n] = $v' "${pkg}" > "${tmp}"
          mv "${tmp}" "${pkg}"
          echo "  re-pinned ${name} to ${prefix}${max} in ${pkg}" >&2
        done < <("${json}" -r --arg s "${section}" \
          '(.[$s] // empty) | to_entries[] | [.key, .value] | @tsv' "${pkg}")
      done
    done
  done < "${holds}"
  if [ "${violations}" -eq 0 ]; then
    echo "Renovate version holds honoured."
    exit 0
  fi
  if [ "{{mode}}" = "repin" ]; then
    echo "Re-pinned ${violations} held dependency range(s)." >&2
    exit 0
  fi
  echo "ERROR: ${violations} Renovate version hold(s) violated." >&2
  exit 1

# Verify every workspace package.json range still satisfies Renovate's holds.
# Read-only; exits 1 after listing each violation.
[group('bun')]
bun-check-holds:
  @just _bun-hold-scan check

# Re-pin any range that breaks a Renovate hold down to the highest published
# version the hold allows, preserving the original range operator.
[group('bun')]
bun-repin-holds:
  @just _bun-hold-scan repin

# Reconcile bun.lock with the current package.json(s) without touching node_modules.
# Re-resolves any dep whose locked version no longer satisfies its package.json range.
[group('bun')]
bun-lockfile-reconcile:
  bun install --lockfile-only

# Preview outdated deps across all workspaces that bun-update-latest-stable
# would bump. Excludes playwright, which moves only with Renovate's playwright
# group because its browsers come from the playwright-web-flake input.
# The "Latest" column maps to what --latest bumps; "Update" to plain bun update.
[group('bun')]
bun-outdated:
  bun outdated --recursive '!playwright' '!@playwright/test'

# Bump all non-playwright deps to latest stable, then reconcile bun.lock and
# regenerate bun.nix. Playwright keeps its current pins (see bun-outdated), and
# any dependency Renovate holds back via allowedVersions is restored to the
# newest version that hold permits.
[group('bun')]
bun-update-latest-stable:
  #!/usr/bin/env bash
  set -euo pipefail

  pkg=packages/docs/package.json
  pw_pins=$(jq -c '.devDependencies | {playwright, "@playwright/test"}' "$pkg")

  echo "=== Phase 1: Renovate version holds in force ==="
  just bun-holds

  echo "=== Phase 2: Bump all deps to latest stable ==="
  just bun-bump-all

  echo "=== Phase 3: Restore playwright pins ==="
  tmp=$(mktemp)
  jq --argjson pins "$pw_pins" '.devDependencies += $pins' "$pkg" > "$tmp"
  mv "$tmp" "$pkg"

  echo "=== Phase 4: Re-pin held deps within Renovate's allowedVersions ==="
  just bun-repin-holds

  echo "=== Phase 5: Reconcile bun.lock ==="
  just bun-lockfile-reconcile

  echo "=== Phase 6: Regenerate bun.nix ==="
  just regenerate-bun-nix

  echo "=== Phase 7: Assert holds survived the reconcile ==="
  just bun-check-holds

  echo "=== Done ==="
  git diff --stat -- package.json packages/docs/package.json bun.lock bun.nix
  echo ""
  echo "Verify playwright pin preserved:"
  grep -E '"(playwright|@playwright/test)":' packages/docs/package.json

## agents

# Regenerate the vendored openspec claude assets from the pinned llm-agents input.
# Runs openspec init in a sandboxed temp dir; rerun after an llm-agents bump.
[group('agents')]
openspec-regen:
  {{nix_cmd}} run .#openspec-refresh-vendored-artifacts

# Materialize this repo's own apm skill packages from the committed lockfile.
# Refuses where home-manager already delivers skills (the repo-local tree would
# shadow them); pass --shadow-user-skills to install anyway.
[group('agents')]
agents-install *args:
  {{nix_cmd}} run .#apm-skills-install -- {{args}}

# Re-resolve apm skill packages' `#main` pins and rewrite the committed lockfile.
# On a home-manager host pass --shadow-user-skills, then remove .agents/skills/.
[group('agents')]
agents-relock *args:
  {{nix_cmd}} run .#apm-skills-install -- --relock {{args}}

# Regenerate pkgs/by-name/apm-skills-compose/skills.json, the committed skill index
# (names, and a `nix hash path` per remote skill) that the compose's tree oracle
# checks. After a deliberate remote ref or apm bump the oracle names each remote
# skill whose hash moved: review those skills' content, run this, review the diff.
# New skill dirs must be git-tracked first.
[group('agents')]
agents-skills-index:
  #!/usr/bin/env bash
  set -euo pipefail
  index=pkgs/by-name/apm-skills-compose/skills.json
  out=$({{nix_stock}} build --no-link --print-out-paths .#apm-skills-compose.unindexed)
  firstParty=$({{nix_stock}} eval --json .#apm-skills-compose.firstPartySkills)
  names=$(find "$out/.claude/skills" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | LC_ALL=C sort | jq -R . | jq -s .)
  remote=$(jq -r --argjson firstParty "$firstParty" '(. - $firstParty)[]' <<<"$names" | while read -r n; do
    jq -n --arg n "$n" --arg hash "$({{nix_stock}} hash path "$out/.claude/skills/$n")" '{($n): $hash}'
  done | jq -s 'add // {}')
  jq -n --argjson names "$names" --argjson remote "$remote" '{names: $names, remote: $remote}' > "$index"
  echo "wrote $index ($(jq '.names | length' "$index") skills, $(jq '.remote | length' "$index") remote hashes)"

# Regenerate .claude-plugin/marketplace.json, .github/plugin/marketplace.json and
# skills.sh.json from the apm.yml manifests and the group directories;
# checks.x86_64-linux.skills-marketplace-drift fails
# until the regenerated files are committed. New group directories must be
# git-tracked first.
[group('agents')]
agents-marketplace:
  {{nix_cmd}} run .#skills-marketplace-write

# Register cameronraysmith/vanixiets from GitHub (default ref main) with apm in an
# isolated HOME and install all 22 groups, remote dependencies included; needs the
# network. Options: --ref REF, --repo OWNER/REPO.
[group('agents')]
agents-marketplace-remote *args:
  {{nix_cmd}} run .#apm-marketplace-validate -- --remote {{args}}

# Compose this repo's agent-context-* apm packages into the repo-root AGENTS.md (vanixiets tier only).
[group('agents')]
agents-context:
  {{nix_cmd}} run .#apm-context-compile

# Compose every agent-context-* tier (core + vcs + vcs-jj + vanixiets) into the repo-root AGENTS.md.
[group('agents')]
agents-context-full:
  {{nix_cmd}} run .#apm-context-compile -- --full

# Judge the comments one jj change adds, as the commit hook judges a staged commit: the
# revision resolves to its commit, which is compared with its first parent.
# Usage: just comment-gate @-
[group('agents')]
comment-gate rev:
  #!/usr/bin/env bash
  set -euo pipefail
  head=$(jj --ignore-working-copy log -r '{{rev}}' --no-graph -T 'commit_id ++ "\n"')
  case "$head" in
    "" | *$'\n'*) echo "comment-gate: {{rev}} must name exactly one change" >&2; exit 2 ;;
  esac
  {{nix_cmd}} run .#comment-gate -- --base "$head^" --head "$head"

# Publish a jj change as a pull request with the app as of origin/main, so other sessions'
# uncommitted files cannot break its evaluation (pkgs/by-name/vanixiets-publish/README.md).
# Usage: just publish <change> <bookmark> <title> [lead-file] [--hold] [--wait]
[group('agents')]
[positional-arguments]
publish +args:
  {{nix_cmd}} run "git+file://$PWD?rev=$(git rev-parse origin/main)#publish" -- "$@"

# Restack a development join's chains onto main@origin and rebuild the join, with the app as of origin/main.
# Usage: just rebuild-join [--no-restack] xsywxmsu
[group('agents')]
[positional-arguments]
rebuild-join +args:
  {{nix_cmd}} run "git+file://$PWD?rev=$(git rev-parse origin/main)#rebuild-join" -- "$@"

# Refresh the generated openwiki wiki against the current tree via the openwiki CLI; metered against the configured model provider.
[group('agents')]
openwiki-refresh:
  OPENWIKI_PROVIDER=openai-chatgpt \
  OPENWIKI_MODEL_ID=gpt-5.6-sol \
  OPENWIKI_REASONING_EFFORT=xhigh \
  OPENWIKI_TELEMETRY_DISABLED=1 \
  bunx -p openwiki@0.5.0 openwiki code --update --print

## terraform/terranix

# Run terraform via terranix flake app (init + apply, arguments not supported)
[group('terraform')]
terraform:
  rm -f terraform/.terraform.lock.hcl
  {{nix_cmd}} run .#terraform

# Link terraform/config.tf.json to the configuration rendered from the current tree, then initialize
[group('terraform')]
terraform-init:
  rm -f terraform/.terraform.lock.hcl
  {{nix_cmd}} run .#terraform.init -- -input=false

# Save terraform plan for review (writes terraform/tfplan)
[group('terraform')]
terraform-plan *ARGS: terraform-init
  {{nix_cmd}} run .#terraform.terraform -- plan -out=tfplan {{ARGS}}

# Apply a saved terraform plan (reads terraform/tfplan)
[group('terraform')]
terraform-apply *ARGS: terraform-init
  {{nix_cmd}} run .#terraform.terraform -- apply tfplan {{ARGS}}

# Run terraform destroy
[group('terraform')]
terraform-destroy *ARGS: terraform-init
  {{nix_cmd}} run .#terraform.terraform -- destroy {{ARGS}}

## clan
# Commands for clan-based machine management (deferred module composition+clan architecture)

# Run all tests (nix flake check)
[group('clan')]
test:
  {{nix_cmd}} flake check

# Run fast validation checks (fleet pins, home exports, secrets, terraform)
[group('clan')]
test-quick:
  @echo "Running fast validation checks..."
  {{nix_cmd}} build .#checks.x86_64-linux.structure-fleet --print-build-logs
  {{nix_cmd}} build .#checks.x86_64-linux.home-module-exports --print-build-logs
  {{nix_cmd}} build .#checks.x86_64-linux.secrets-encryption-integrity --print-build-logs
  {{nix_cmd}} build .#checks.x86_64-linux.terraform-validate --print-build-logs
  @echo "✓ All validation checks passed"

# Run integration tests (VM tests - Linux only)
[group('clan')]
test-integration:
  @echo "Running VM integration tests (Linux only)..."
  @echo ""
  @echo "TC-005: VM test framework validation"
  {{nix_cmd}} build .#checks.x86_64-linux.vm-test-framework --print-build-logs
  @echo ""
  @echo "TC-010: VM boot all machines"
  {{nix_cmd}} build .#checks.x86_64-linux.vm-boot-all-machines --print-build-logs
  @echo ""
  @echo "All VM integration tests passed!"

# Build all machine configurations using nom
[group('clan')]
build-all:
  @echo "Building all machine configurations..."
  nom build .#nixosConfigurations.cinnabar.config.system.build.toplevel
  nom build .#nixosConfigurations.electrum.config.system.build.toplevel
  nom build .#darwinConfigurations.blackphos.system
  nom build .#darwinConfigurations.stibnite.system
  @echo "All machines built successfully"

# Build a specific machine configuration
[group('clan')]
build-machine machine:
  nom build .#nixosConfigurations.{{machine}}.config.system.build.toplevel || \
  nom build .#darwinConfigurations.{{machine}}.system

# Show flake outputs
[group('clan')]
clan-show:
  {{nix_cmd}} flake show

# Show flake metadata
[group('clan')]
clan-metadata:
  {{nix_cmd}} flake metadata

## observability

# PromQL against magnetite's telemetry store: just obs-promql [--table] '<query>' [--start T --end T --step D]
[group('observability')]
[positional-arguments]
obs-promql *args:
  @{{nix_cmd}} run --no-warn-dirty .#obs-query -- promql "$@"

# SQL against a database of magnetite's telemetry store: just obs-sql <db> [--table] '<sql>'
[group('observability')]
[positional-arguments]
obs-sql db *args:
  @{{nix_cmd}} run --no-warn-dirty .#obs-query -- sql "$@"

# Read agent traces from Langfuse Cloud, read-only: just langfuse-query [--table] traces|trace|session|search|api ...
[group('observability')]
[positional-arguments]
langfuse-query *args:
  @{{nix_cmd}} run --no-warn-dirty .#langfuse-query -- "$@"

## docs

# Install workspace dependencies
[group('docs')]
install:
  bun install {{ if env("CI", "") != "" { "--frozen-lockfile" } else { "" } }}

# Start documentation development server
[group('docs')]
docs-dev:
  cd packages/docs && bun run dev

# Build the documentation site
[group('docs')]
docs-build: diagrams-build
  cd packages/docs && bun run build

# Preview the built documentation site
[group('docs')]
docs-preview:
  cd packages/docs && bun run preview

# Format documentation code with Biome
[group('docs')]
docs-format:
  cd packages/docs && bun run format

# Lint documentation code with Biome
[group('docs')]
docs-lint:
  cd packages/docs && bun run lint

# Check and fix documentation code with Biome
[group('docs')]
docs-check:
  cd packages/docs && bun run check:fix

# Validate internal and external links in documentation
[group('docs')]
docs-linkcheck:
  nix build --accept-flake-config .#checks.$(nix eval --raw --impure --expr builtins.currentSystem).package-vanixiets-docs-test-linkcheck

## diagrams

# Compile all typst and fleet-topology D2 diagrams to SVG and optimize for web
[group('diagrams')]
diagrams-build:
  #!/usr/bin/env bash
  set -euo pipefail
  echo "Compiling typst diagrams to SVG..."
  cd packages/docs/diagrams
  for typ in *.typ; do
    [ -f "$typ" ] || continue
    name="${typ%.typ}"
    echo "  $typ -> $name.svg"
    typst compile --format svg "$typ" "../public/diagrams/$name.svg"
  done
  echo "Rendering fleet topology views with d2..."
  for view in fleet network; do
    echo "  topology/$view.d2 -> topology-$view.svg"
    d2 --layout elk "topology/$view.d2" "../public/diagrams/topology-$view.svg"
  done
  echo "Optimizing SVGs with svgo..."
  cd ..
  for svg in public/diagrams/*.svg; do
    [ -f "$svg" ] || continue
    echo "  Optimizing $(basename "$svg")"
    svgo --quiet "$svg" -o "$svg"
  done
  echo "Done. Diagrams in packages/docs/public/diagrams/"

# Compile a single typst diagram (without optimization)
[group('diagrams')]
diagrams-compile name:
  cd packages/docs/diagrams && typst compile --format svg "{{name}}.typ" "../public/diagrams/{{name}}.svg"

# Watch typst diagrams for changes and recompile
[group('diagrams')]
diagrams-watch:
  cd packages/docs/diagrams && typst watch --format svg reading-paths.typ ../public/diagrams/reading-paths.svg

# Regenerate the committed fleet map (packages/docs/diagrams/topology/) from
# flake.lib.fleetTopology; checks.x86_64-linux.fleet-topology-fresh fails until
# a placement change has run this
[group('diagrams')]
topology-generate:
  #!/usr/bin/env bash
  set -euo pipefail
  dir=packages/docs/diagrams/topology
  mkdir -p "$dir"
  for name in fleet.json fleet.d2 network.d2 fleet-table.md; do
    nix eval --raw ".#lib.fleetTopology.files.\"$name\"" > "$dir/$name"
    echo "  $dir/$name"
  done

# Run all documentation tests
[group('docs')]
docs-test:
  cd packages/docs && bun run test

# Run documentation unit tests
[group('docs')]
docs-test-unit:
  cd packages/docs && bun run test:unit

# Run documentation E2E tests
[group('docs')]
docs-test-e2e:
  cd packages/docs && bun run test:e2e

# Open Playwright HTML report from last E2E test run
[group('docs')]
docs-test-e2e-report:
  cd packages/docs && bunx playwright show-report

# Generate documentation test coverage report
[group('docs')]
docs-test-coverage:
  cd packages/docs && bun run test:coverage

# Docs recipes run the deploy-docs program instead of calling wrangler
# directly, so local runs share its single wrangler invocation path, whose
# argv deploy-docs-rehearsal checks against the real pinned wrangler.
# Wraps with `sops exec-env secrets/shared.yaml '<cmd>'` so
# CLOUDFLARE_API_TOKEN and CLOUDFLARE_ACCOUNT_ID are exported for
# deploy-docs, which reads its secrets from the environment only.
# `sops exec-env` requires exactly two positional args (file + single
# shell-command string), so the nix-run invocation is one arg, with the
# commit resolved beforehand by the recipe's shell.

# Deploy documentation as the Cloudflare Preview <name> (default: the branch)
[group('docs')]
docs-deploy-preview name=`git branch --show-current`:
  rev="$(git rev-parse HEAD)" && sops exec-env secrets/shared.yaml \
    "nix run --accept-flake-config .#deploy-docs -- preview --rev $rev --name '{{name}}' --deployed-by $(whoami)"

# Deploy documentation to Cloudflare Workers (production); exits 0 without
# deploying unless HEAD is main's head on GitHub.
[group('docs')]
docs-deploy-production:
  rev="$(git rev-parse HEAD)" && sops exec-env secrets/shared.yaml \
    "nix run --accept-flake-config .#deploy-docs -- production --rev $rev --deployed-by $(whoami)"

# List the most recent Cloudflare deployments of infra-docs
[group('docs')]
docs-deployments limit="10":
  sops exec-env secrets/shared.yaml \
    "nix run --accept-flake-config .#deploy-docs -- deployments --limit {{limit}}"

# Tail live logs from the infra-docs Worker
[group('docs')]
docs-tail:
  sops exec-env secrets/shared.yaml \
    "nix run --accept-flake-config .#deploy-docs -- tail"

# List the most recent Cloudflare versions of infra-docs
[group('docs')]
docs-versions limit="10":
  sops exec-env secrets/shared.yaml \
    "nix run --accept-flake-config .#deploy-docs -- versions --limit {{limit}}"

## containers
# Unified container builds using pkgsCross
# Works identically on x86_64-linux, aarch64-linux, and aarch64-darwin
# pkgsCross auto-optimizes: native when host == target, cross-compile otherwise

# Build a container for target architecture (x86_64 or aarch64)
[group('containers')]
container-build CONTAINER="fd" TARGET="aarch64":
  {{nix_cmd}} build '.#{{CONTAINER}}Container-{{TARGET}}'

# Build containers for both architectures
[group('containers')]
container-build-all CONTAINER="fd":
  @echo "Building x86_64-linux..."
  {{nix_cmd}} build '.#{{CONTAINER}}Container-x86_64' -o result-x86_64
  @echo "Building aarch64-linux..."
  {{nix_cmd}} build '.#{{CONTAINER}}Container-aarch64' -o result-aarch64
  @echo "✓ Both architectures built successfully"

# Push multi-arch manifest to registry (requires GITHUB_TOKEN)
# TAGS: comma-separated additional tags applied via crane (no re-upload)
[group('containers')]
container-push CONTAINER="fd" VERSION="1.0.0" TAGS="":
  VERSION={{VERSION}} TAGS={{TAGS}} {{nix_cmd}} run --impure '.#{{CONTAINER}}Manifest'

# Push single-arch manifest (x86_64 only)
[group('containers')]
container-push-x86 CONTAINER="fd" VERSION="1.0.0" TAGS="":
  VERSION={{VERSION}} TAGS={{TAGS}} {{nix_cmd}} run --impure '.#{{CONTAINER}}Manifest-x86_64'

# Push single-arch manifest (aarch64 only)
[group('containers')]
container-push-arm CONTAINER="fd" VERSION="1.0.0" TAGS="":
  VERSION={{VERSION}} TAGS={{TAGS}} {{nix_cmd}} run --impure '.#{{CONTAINER}}Manifest-aarch64'

# Load container image to Docker daemon via nix2container
[group('containers')]
container-load CONTAINER="fd" TARGET="aarch64":
  {{nix_cmd}} run '.#{{CONTAINER}}Container-{{TARGET}}.copyToDockerDaemon'

# Test container by running with --help
[group('containers')]
container-test BINARY="fd":
  docker run --rm {{BINARY}}:latest --help

# Complete workflow: build, load, and test a container
[group('containers')]
container-all CONTAINER="fd" BINARY="" TARGET="aarch64":
  #!/usr/bin/env bash
  set -euo pipefail
  BINARY="${BINARY:-$CONTAINER}"
  just container-build {{CONTAINER}} {{TARGET}}
  just container-load {{CONTAINER}} {{TARGET}}
  just container-test "$BINARY"

# Verify container architecture metadata
[group('containers')]
container-verify CONTAINER="fd" TARGET="aarch64":
  #!/usr/bin/env bash
  set -euo pipefail
  RESULT=$({{nix_cmd}} build '.#{{CONTAINER}}Container-{{TARGET}}' --no-link --print-out-paths)
  echo "Container: $RESULT"
  echo "Architecture: $(jq -r '.arch' "$RESULT")"
  echo "Layers: $(jq '.layers | length' "$RESULT")"

# Defined containers - keep in sync with containerDefs in modules/containers/default.nix
# CI uses `nix eval .#containerMatrix` for discovery; this is for local convenience
_containers := "fd rg"

# Show container matrix from Nix (same data CI uses)
[group('containers')]
container-matrix:
  @echo "=== Container Matrix (from Nix) ==="
  @{{nix_cmd}} eval .#containerMatrix --json | jq .

# Build all defined containers for all architectures
[group('containers')]
container-build-all-defs:
  #!/usr/bin/env bash
  set -euo pipefail
  for container in {{_containers}}; do
    echo "=== Building $container for all architectures ==="
    just container-build-all "$container"
  done
  echo "✓ All containers built successfully"

# Push all defined container manifests to registry
[group('containers')]
container-push-all VERSION="1.0.0" TAGS="":
  #!/usr/bin/env bash
  set -euo pipefail
  for container in {{_containers}}; do
    echo "=== Pushing $container manifest (version {{VERSION}}, tags: ${TAGS:-auto}) ==="
    just container-push "$container" "{{VERSION}}" "{{TAGS}}"
  done
  echo "✓ All manifests pushed successfully"

# Complete workflow: build and push all containers
[group('containers')]
container-release VERSION="1.0.0" TAGS="":
  #!/usr/bin/env bash
  set -euo pipefail
  echo "=== Building all containers ==="
  just container-build-all-defs
  echo ""
  echo "=== Pushing all manifests ==="
  just container-push-all "{{VERSION}}" "{{TAGS}}"
  echo ""
  echo "✓ Release complete: version {{VERSION}}"
  if [[ -n "{{TAGS}}" ]]; then
    echo "  Additional tags: {{TAGS}}"
  fi

## k3d

# Create local k3d cluster with OrbStack and bootstrap secrets
# Note: DNS configuration happens in k3d-deploy after Cilium CNI is ready
[group('k3d')]
k3d-up:
  # The cluster config volume-mounts this host path at /manifests; k3d only warns
  # when it is absent, leaving the mount unusable for the rest of the run.
  @mkdir -p /tmp/k3d-manifests
  ctlptl apply -f "$({{nix_stock}} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"
  @just k3d-bootstrap-secrets

# Bootstrap secrets required before first deployment (idempotent)
# Supports both CI (SOPS_AGE_KEY env var) and local dev (file-based) workflows
# Body lives in modules/apps/cluster/k3d-bootstrap-secrets.{nix,sh}.
[group('k3d')]
k3d-bootstrap-secrets *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-bootstrap-secrets -- {{ARGS}}

# Configure CoreDNS to answer <name>.<a.b.c.d>.sslip.io in-cluster with a.b.c.d;
# only other sslip.io names are still forwarded to public DNS resolvers
# Body lives in modules/apps/cluster/k3d-configure-dns.{nix,sh}.
[group('k3d')]
k3d-configure-dns *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-configure-dns -- {{ARGS}}

# Delete local k3d cluster
[group('k3d')]
k3d-down:
  ctlptl delete -f "$({{nix_stock}} build --no-warn-dirty --no-link --print-out-paths .#k3d-cluster-config)"

# Show k3d cluster status
[group('k3d')]
k3d-status:
  k3d cluster list

# Deploy to k3d cluster using staged deployment (foundation then infrastructure)
# This mirrors the kargo pattern of sequential helm --wait installs but declaratively.
# Foundation (CNI) must be ready before infrastructure pods can schedule.
[group('k3d')]
k3d-deploy:
  #!/usr/bin/env bash
  set -euo pipefail

  echo "=== Stage 1: Foundation (CNI) ==="
  {{nix_cmd}} run .#k8s-deploy-local-k3d-foundation -- --yes

  echo ""
  echo "Waiting for Cilium pods to be created..."
  sleep 5  # Brief delay for pods to be scheduled

  echo "Waiting for Cilium Agent to be ready..."
  kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-agent -n kube-system --timeout=300s

  echo "Waiting for Cilium Operator to be ready..."
  kubectl wait --for=condition=Ready pods -l app.kubernetes.io/name=cilium-operator -n kube-system --timeout=300s

  echo ""
  echo "=== Configure CoreDNS (requires CNI) ==="
  just k3d-configure-dns

  echo ""
  echo "=== Stage 2: Infrastructure (CRDs) ==="
  # First pass: applies CRDs in prio-10, CRs may fail (CRDs not yet registered)
  {{nix_cmd}} run .#k8s-deploy-local-k3d-infrastructure -- --yes || true

  echo ""
  echo "Waiting for CRDs to be established..."
  kubectl wait --for=condition=Established crd/sopssecrets.isindir.github.com --timeout=60s
  kubectl wait --for=condition=Established crd/appprojects.argoproj.io --timeout=60s
  kubectl wait --for=condition=Established crd/applications.argoproj.io --timeout=60s
  kubectl wait --for=condition=Established crd/applicationsets.argoproj.io --timeout=60s

  echo ""
  echo "=== Stage 2: Infrastructure (CRs) ==="
  # Second pass: CRDs are now registered, CRs will succeed
  {{nix_cmd}} run .#k8s-deploy-local-k3d-infrastructure -- --yes

  echo ""
  echo "=== Deployment complete ==="
  kubectl get pods -A

# Deploy only foundation layer (Cilium CNI) - use for debugging or manual staging
[group('k3d')]
k3d-deploy-foundation:
  {{nix_cmd}} run .#k8s-deploy-local-k3d-foundation -- --yes

# Deploy only infrastructure layer - use after foundation is ready
[group('k3d')]
k3d-deploy-infrastructure:
  {{nix_cmd}} run .#k8s-deploy-local-k3d-infrastructure -- --yes

# Full k3d workflow: create cluster, bootstrap secrets, deploy all layers
# Body lives in modules/apps/cluster/k3d-full.{nix,sh}; delegates back to
# the k3d-down, k3d-up, and k3d-deploy recipes above.
[group('k3d')]
k3d-full *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-full -- {{ARGS}}

# Run all kubernetes tests (foundation + infrastructure)
[group('k3d')]
k3d-test:
  chainsaw test kubernetes/tests/local-k3d/

# Run only foundation tests
[group('k3d')]
k3d-test-foundation:
  chainsaw test kubernetes/tests/local-k3d/foundation/

# Run only infrastructure tests
[group('k3d')]
k3d-test-infrastructure:
  chainsaw test kubernetes/tests/local-k3d/infrastructure/

# Run tests with coverage report showing tested vs deployed resources
# Respects NO_COLOR env var and auto-detects CI environments
# Body lives in modules/apps/cluster/k3d-test-coverage.{nix,sh};
# scripts/k3d-test-coverage.sh retained as a thin backward-compat shim.
[group('k3d')]
k3d-test-coverage *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-test-coverage -- {{ARGS}}

# Wait for kluctl-deployed foundation and infrastructure pods to be ready
# Body lives in modules/apps/cluster/k3d-wait-ready.{nix,sh}.
[group('k3d')]
k3d-wait-ready *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-wait-ready -- {{ARGS}}

# Wait for all ArgoCD Applications to reach Synced + Healthy status
# Body lives in modules/apps/cluster/k3d-wait-argocd-sync.{nix,sh}.
[group('k3d')]
k3d-wait-argocd-sync *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-wait-argocd-sync -- {{ARGS}}

# Full integration test: cluster creation, deployment, GitOps sync, and validation
# Alias for k3d-integration-ci so local and CI runs exercise one code path.
# Integration testing deliberately does not go through the ADR-006 private repo:
# it needs no clone, no PAT, and no network. Use nixidy-full for the deploy path.
[group('k3d')]
k3d-integration *ARGS:
  @just k3d-integration-ci {{ARGS}}

# Full CI integration test: local manifests, cluster, GitOps sync, tests
# Uses file:///manifests instead of remote repo - no GitHub credentials needed
# The /tmp/k3d-manifests directory is volume-mounted into the cluster at /manifests
# Body lives in modules/apps/cluster/k3d-integration-ci.{nix,sh}.
[group('k3d')]
k3d-integration-ci *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#k3d-integration-ci -- {{ARGS}}

## nixidy (Phase 4 GitOps)
# Per ADR-006: Rendered manifests are pushed to separate private repos per cluster.
# local-k3d manifests → github.com/cameronraysmith/local-k3d, checked out as a
# sibling of this worktree. nixidy-push clones it if it is not there yet.

# Path to local-k3d manifest repository; keep in sync with nixidy-push.sh
local_k3d_repo := env("LOCAL_K3D_REPO", parent_directory(justfile_directory()) / "local-k3d")

# Build nixidy manifests for local-k3d environment (renders to ./result)
# Body lives in modules/apps/cluster/nixidy-build.{nix,sh}.
[group('nixidy')]
nixidy-build *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#nixidy-build -- {{ARGS}}

# Show nixidy environment info
[group('nixidy')]
nixidy-info:
  {{nix_cmd}} run .#nixidy -- info .#local-k3d

# Push rendered manifests to local-k3d private repository
# Prerequisites: nixidy-build must be run first, local-k3d repo must exist
# Body lives in modules/apps/cluster/nixidy-push.{nix,sh}.
# LOCAL_K3D_REPO env var overrides the default target path; justfile-
# level local_k3d_repo is preserved as a convenience for scripted callers.
[group('nixidy')]
nixidy-push *ARGS:
  LOCAL_K3D_REPO="{{ local_k3d_repo }}" {{nix_cmd}} run --no-warn-dirty .#nixidy-push -- {{ARGS}}

# Build and push manifests in one step
# Body lives in modules/apps/cluster/nixidy-sync.{nix,sh}.
[group('nixidy')]
nixidy-sync *ARGS:
  LOCAL_K3D_REPO="{{ local_k3d_repo }}" {{nix_cmd}} run --no-warn-dirty .#nixidy-sync -- {{ARGS}}

# Bootstrap ArgoCD app-of-apps (transition from Phase 3 to Phase 4)
# Prerequisites: k3d-full must complete, manifests must be pushed to local-k3d repo
# Note: ArgoCD needs credentials to access private repo (configure via argocd CLI or UI)
# Body lives in modules/apps/cluster/nixidy-bootstrap.{nix,sh}.
[group('nixidy')]
nixidy-bootstrap *ARGS:
  {{nix_cmd}} run --no-warn-dirty .#nixidy-bootstrap -- {{ARGS}}

# Full GitOps workflow: Phase 3 bootstrap + Phase 4 ArgoCD takeover
# Note: Requires local-k3d repo to exist and ArgoCD to have access credentials
[group('nixidy')]
nixidy-full:
  #!/usr/bin/env bash
  set -euo pipefail

  echo "=== Phase 3: Bootstrap (easykubenix/kluctl) ==="
  just k3d-full

  echo ""
  echo "=== Phase 4: Render and push manifests ==="
  just nixidy-sync

  echo ""
  echo "=== Phase 4: GitOps (nixidy/ArgoCD) ==="
  echo "Waiting for ArgoCD to be fully ready..."
  kubectl wait --for=condition=Available deployment/argocd-server -n argocd --timeout=120s

  echo ""
  echo "Applying app-of-apps bootstrap Application..."
  {{nix_cmd}} run .#nixidy -- bootstrap .#local-k3d | kubectl apply -f -

  echo ""
  echo "=== GitOps transition complete ==="
  echo "ArgoCD will now manage all applications via sync waves."
  echo "Access ArgoCD UI: kubectl port-forward svc/argocd-server -n argocd 8080:80"
  echo ""
  echo "NOTE: ArgoCD needs credentials to access the private local-k3d repo."
  echo "Configure via: argocd repo add https://github.com/cameronraysmith/local-k3d.git --username <user> --password <token>"

## secrets

# Scan repository for hardcoded secrets (full history)
[group('secrets')]
scan-secrets:
  gitleaks detect --verbose --redact

# Scan staged changes for secrets (pre-commit)
[group('secrets')]
scan-staged:
  gitleaks protect --staged --verbose --redact

# Show existing secrets using sops
[group('secrets')]
show:
  @echo "=== Shared secrets (secrets/shared.yaml) ==="
  @sops -d secrets/shared.yaml
  @echo
  @echo "=== Test secrets (secrets/test.yaml) ==="
  @sops -d secrets/test.yaml

# Create empty dotenv from template
[group('secrets')]
seed-dotenv:
  @cp .template.env .env

# Export unique secrets to dotenv format using sops
[group('secrets')]
export:
  @echo "# Exported from sops secrets" > .secrets.env
  @sops exec-env secrets/shared.yaml 'env | grep -E "CACHIX_AUTH_TOKEN|GITHUB_TOKEN"' >> .secrets.env
  @sort -u .secrets.env -o .secrets.env

# Check secrets are available in sops environment.
[group('secrets')]
check-secrets:
  @printf "Check sops environment for secrets\n\n"
  @sops exec-env secrets/shared.yaml 'env | grep -E "GITHUB|CACHIX" | sed "s/=.*$/=***REDACTED***/"'

# Save KUBECONFIG to file (using sops - requires KUBECONFIG secret to be added)
[group('secrets')]
get-kubeconfig:
  @sops exec-env secrets/shared.yaml 'echo "$KUBECONFIG"' > kubeconfig.yaml || echo "KUBECONFIG not found in secrets/shared.yaml"

# Edit a sops encrypted file
[group('secrets')]
edit-secret file:
  @sops {{ file }}

# Create a new sops encrypted file
[group('secrets')]
new-secret file:
  @sops {{ file }}

# Show specific secret value from shared secrets
[group('secrets')]
get-shared-secret key:
  @sops -d --extract '["{{ key }}"]' secrets/shared.yaml

# Run command with all shared secrets as environment variables
[group('secrets')]
run-with-secrets +command:
  @sops exec-env secrets/shared.yaml '{{ command }}'

# Validate all sops encrypted files can be decrypted
[group('secrets')]
validate-secrets:
  @echo "Validating sops encrypted files..."
  @for file in $(find secrets -name "*.yaml" -not -name ".sops.yaml"); do \
    echo "Testing: $file"; \
    sops -d "$file" > /dev/null && echo "  ● Valid" || echo "  ⊘ Failed"; \
  done

## CI/CD

# Trigger CI workflow and wait for result (blocking)
[group('CI/CD')]
ci-run-watch workflow="ci.yaml":
    #!/usr/bin/env bash
    set -euo pipefail

    echo "triggering workflow: {{workflow}} on branch: $(git branch --show-current)"
    gh workflow run {{workflow}} --ref $(git branch --show-current)

    sleep 5

    RUN_ID=$(gh run list --workflow={{workflow}} --limit 1 --json databaseId --jq '.[0].databaseId')

    echo "watching run: $RUN_ID"
    gh run watch "$RUN_ID" --exit-status

# View latest CI run status and details
[group('CI/CD')]
ci-status workflow="ci.yaml":
    @gh run list --workflow={{workflow}} --limit 1

# View latest CI run logs
[group('CI/CD')]
ci-logs workflow="ci.yaml":
    @RUN_ID=$(gh run list --workflow={{workflow}} --limit 1 --json databaseId --jq '.[0].databaseId'); \
    gh run view "$RUN_ID" --log

# View only failed logs from latest CI run
[group('CI/CD')]
ci-logs-failed workflow="ci.yaml":
    @RUN_ID=$(gh run list --workflow={{workflow}} --limit 1 --json databaseId --jq '.[0].databaseId'); \
    gh run view "$RUN_ID" --log-failed

# Validate latest CI run comprehensively
[group('CI/CD')]
ci-validate workflow="ci.yaml" run_id="":
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{run_id}}" ]; then
        RUN_ID=$(gh run list --workflow={{workflow}} --limit 1 --json databaseId --jq '.[0].databaseId')
    else
        RUN_ID="{{run_id}}"
    fi
    ./scripts/ci/validate-run.sh "$RUN_ID"

# Debug specific failed job from latest CI run
[group('CI/CD')]
ci-debug-job workflow="ci.yaml" job_name="nix (aarch64-darwin)":
    @RUN_ID=$(gh run list --workflow={{workflow}} --limit 1 --json databaseId --jq '.[0].databaseId'); \
    JOB_ID=$(gh run view "$RUN_ID" --json jobs --jq ".jobs[] | select(.name == \"{{job_name}}\") | .databaseId"); \
    gh run view --job "$JOB_ID" --log

# Update github secrets for repo from environment variables
[group('CI/CD')]
ghsecrets repo="cameronraysmith/vanixiets": # gitleaks:allow
  @echo "secrets before updates:"
  @echo
  PAGER=cat gh secret list --repo={{ repo }}
  @echo
  sops exec-env secrets/shared.yaml 'unset GITHUB_TOKEN && gh secret set CACHIX_AUTH_TOKEN --repo={{ repo }} --body="$CACHIX_AUTH_TOKEN"'
  sops exec-env secrets/shared.yaml 'unset GITHUB_TOKEN && gh secret set FAST_FORWARD_PAT --repo={{ repo }} --body="$FAST_FORWARD_PAT"'
  @echo
  @echo secrets after updates:
  @echo
  PAGER=cat gh secret list --repo={{ repo }}

# List available workflows and associated jobs.
[group('CI/CD')]
list-workflows:
  @act -l

# Execute ci.yaml workflow locally via act.
[group('CI/CD')]
test-flake-workflow:
  @sops exec-env secrets/shared.yaml 'act workflow_dispatch \
  -W ".github/workflows/ci.yaml" \
  -j nixci \
  -s GITHUB_TOKEN -s CACHIX_AUTH_TOKEN \
  --matrix os:ubuntu-latest \
  --container-architecture linux/amd64'

ratchet_base := "ratchet"

# List of GitHub Actions workflows
gha_workflows := "./.github/workflows/flake.yaml"

# Pin GitHub Actions workflow versions to commit SHAs
[group('CI/CD')]
ratchet-pin:
    @RATCHET_BASE="{{ratchet_base}}" GHA_WORKFLOWS="{{gha_workflows}}" ./scripts/ci/ratchet-workflow.sh pin

# Unpin GitHub Actions workflow versions to semantic versions
[group('CI/CD')]
ratchet-unpin:
    @RATCHET_BASE="{{ratchet_base}}" GHA_WORKFLOWS="{{gha_workflows}}" ./scripts/ci/ratchet-workflow.sh unpin

# Update GitHub Actions workflow versions to latest
[group('CI/CD')]
ratchet-update:
    @RATCHET_BASE="{{ratchet_base}}" GHA_WORKFLOWS="{{gha_workflows}}" ./scripts/ci/ratchet-workflow.sh update

# Upgrade GitHub Actions workflow versions across major versions
[group('CI/CD')]
ratchet-upgrade:
    @RATCHET_BASE="{{ratchet_base}}" GHA_WORKFLOWS="{{gha_workflows}}" ./scripts/ci/ratchet-workflow.sh upgrade

# Test cachix push/pull with a simple derivation
[group('CI/CD')]
test-cachix:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Testing cachix push/pull..."

    STORE_PATH=$({{nix_cmd}} build nixpkgs#hello --no-link --print-out-paths)
    echo "Built: $STORE_PATH"

    echo "Pushing to cachix..."
    sops exec-env secrets/shared.yaml "cachix push \$CACHIX_CACHE_NAME $STORE_PATH"

    CACHE_NAME=$(sops exec-env secrets/shared.yaml 'echo $CACHIX_CACHE_NAME')
    echo "● Push completed. Verify at: https://app.cachix.org/cache/$CACHE_NAME"
    echo "Store path: $STORE_PATH"

# Build darwin system and push to cachix (run after just verify or just activate)
[group('CI/CD')]
cache-darwin-system:
    #!/usr/bin/env bash
    set -euo pipefail

    HOSTNAME=$(hostname)
    echo "Building darwin system for $HOSTNAME..."
    CACHE_NAME=$(sops exec-env secrets/shared.yaml 'echo $CACHIX_CACHE_NAME')
    echo "Cache: https://app.cachix.org/cache/$CACHE_NAME"
    echo ""

    FLAKE_OUTPUT=".#darwinConfigurations.$HOSTNAME.system"
    echo "Checking if system is already cached..."
    if {{nix_cmd}} path-info --store "https://$CACHE_NAME.cachix.org" "$FLAKE_OUTPUT" &>/dev/null; then
        CACHED_PATH=$({{nix_cmd}} path-info --store "https://$CACHE_NAME.cachix.org" "$FLAKE_OUTPUT")
        echo "✓ System already cached: $CACHED_PATH"
        echo ""
        read -p "Push again anyway? (y/N) " -n 1 -r
        echo
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            echo "Skipping. System is already in cachix."
            exit 0
        fi
    fi

    echo "Building system configuration..."
    SYSTEM_PATH=$(nom build "$FLAKE_OUTPUT" --no-link --print-out-paths 2>&1 | tail -1)

    if [ -z "$SYSTEM_PATH" ] || [ ! -e "$SYSTEM_PATH" ]; then
        echo "⊘ Failed to build system or get store path"
        exit 1
    fi

    echo "Built: $SYSTEM_PATH"
    echo ""

    echo "Pushing system and all dependencies to cachix..."
    echo "(This may take several minutes depending on what's not already cached)"
    nix-store --query --requisites --include-outputs "$SYSTEM_PATH" | \
        sops exec-env secrets/shared.yaml "cachix push \$CACHIX_CACHE_NAME"

    echo ""
    echo "● Successfully pushed darwin system to cachix"
    echo "   Cache: https://app.cachix.org/cache/$CACHE_NAME"
    echo "   System: $SYSTEM_PATH"
    echo ""
    echo "Other machines can now pull from cachix instead of rebuilding."

# List all packages in packages/ directory
[group('CI/CD')]
list-packages:
  @ls -1 packages/

# List packages in JSON format, as the release-packages effect enumerates them
# Body lives in modules/apps/cluster/list-packages-json.{nix,sh}.
[group('CI/CD')]
list-packages-json *ARGS:
  @{{nix_cmd}} run --no-warn-dirty .#list-packages-json -- {{ARGS}}

# Validate package structure
[group('CI/CD')]
validate-package package:
  @echo "Validating package: {{ package }}"
  @test -d "packages/{{ package }}" || (echo "Package directory not found" && exit 1)
  @test -f "packages/{{ package }}/package.json" || (echo "package.json not found" && exit 1)
  @echo "✓ Package {{ package }} is valid"

# Test a package (install, unit tests, coverage, build, e2e)
[group('CI/CD')]
test-package package:
  cd packages/{{ package }} && bun install && bun run test:unit && bun run test:coverage && bun run build && bun run test:e2e

# Run the release flake app with passthrough args (see modules/apps/release/release.{nix,sh})
# Examples:
#   just release --help
#   just release info packages/docs
#   just release packages/docs -- --dry-run
[group('CI/CD')]
release *args:
  {{nix_cmd}} run --no-warn-dirty .#release -- {{args}}

# Release a package using semantic-release. dry_run="true" runs semantic-release's
# own --dry-run with the production plugin list, so GITHUB_TOKEN is still required.
[group('CI/CD')]
release-package package dry_run="false":
  nix run --accept-flake-config .#release -- packages/{{package}} {{ if dry_run == "true" { "-- --dry-run" } else { "" } }}

# CREDENTIAL: `gh auth token` first; the sops GITHUB_TOKEN is a fallback that is
# not trusted -- it holds a `gho_` OAuth App token that currently 401s. The
# credential is verified against https://api.github.com/user before renovate
# starts, because without a working token lookups do not fail, they silently
# return no updates. The value never appears in argv.
#
# WHICH VARIABLE, and why collapsing them silently breaks this recipe:
# GITHUB_COM_TOKEN authenticates github.com *lookups* (renovate turns it into a
# global github host rule), RENOVATE_TOKEN is the *platform* credential, and a
# bare GITHUB_TOKEN is listed as unsupported and deleted --
# lib/workers/global/config/parse/env.ts.
#
# Default (`just renovate`): `renovate --platform=local` over the working tree.
# Its branch, PR and issue functions are stubs, so it cannot create a branch,
# commit, PR or issue at all -- lib/modules/platform/local/index.ts. The token
# is read authority for lookups, which is why a token in the default is safe.
#
# Real run (`just renovate false`): platform=github against the real repository.
# IT MUTATES IT -- pushes branches, opens, updates and closes pull requests, and
# edits the dependency dashboard issue. The hosted Renovate app owns real runs
# here; normally you should not invoke this at all.
#
# Cache is pinned to .direnv/renovate, which .gitignore already covers.
#
# OUTPUT: `just renovate` prints a summary table -- depName, currentValue and
# the proposed update -- for every dependency renovate resolved a version for,
# grouped by manager. It gets that by running renovate at LOG_LEVEL=debug with
# LOG_FORMAT=json and reading the one `packageFiles with updates` record, which
# is where the extracted deps and their computed updates actually live; the
# ~3600 lines of pretty-printed debug around it are what made a default run
# unreadable. Setting LOG_LEVEL in the environment restores the raw firehose
# verbatim, so `LOG_LEVEL=debug just renovate` is exactly the old behaviour.
#
# Preview renovate's decisions: dry run by default, `just renovate false` is real.
[group('CI/CD')]
renovate dry_run="true":
  #!/usr/bin/env bash
  set -euo pipefail

  repo="cameronraysmith/vanixiets"
  cache_dir="{{justfile_directory()}}/.direnv/renovate"

  # Credential, in order: the live gh session, then the sops fallback. Neither
  # branch ever emits the value; sops expands it only inside its own shell.
  token=""
  token_source=""
  if command -v gh >/dev/null 2>&1 && gh auth status >/dev/null 2>&1; then
    token="$(gh auth token 2>/dev/null || true)"
    token_source="gh auth token"
  fi
  if [ -z "${token}" ]; then
    token="$(sops exec-env secrets/shared.yaml 'printf %s "${GITHUB_TOKEN:-}"' 2>/dev/null || true)"
    token_source="GITHUB_TOKEN from secrets/shared.yaml"
  fi
  if [ -z "${token}" ]; then
    echo "error: no GitHub credential available." >&2
    echo "       Tried 'gh auth token', then GITHUB_TOKEN in secrets/shared.yaml." >&2
    echo "       Fix either one: run 'gh auth login', or restore sops access --" >&2
    echo "       sops cannot decrypt the file (no age key on this machine) or the" >&2
    echo "       key is missing from it; verify with 'just check-secrets'." >&2
    echo "       renovate was not started and nothing was written." >&2
    exit 1
  fi

  # Verify before handing it to renovate: a rejected credential must fail here,
  # with its status, not as a warning buried in renovate's JSON output. The
  # header is passed on stdin so the value never appears in any argv.
  status="$(printf 'header = "Authorization: Bearer %s"\n' "${token}" |
    curl --silent --show-error --config - --output /dev/null \
      --write-out '%{http_code}' https://api.github.com/user || true)"
  if [ "${status}" != "200" ]; then
    echo "error: this credential is rejected by GitHub (HTTP ${status:-none})." >&2
    echo "       Source: ${token_source}." >&2
    echo "       Remedies: run 'gh auth login' to refresh the gh session, or fix" >&2
    echo "       GITHUB_TOKEN in secrets/shared.yaml -- its stored value is a gho_" >&2
    echo "       OAuth App token, which dies when gh re-authenticates or revokes." >&2
    echo "       renovate was not started and nothing was written." >&2
    exit 1
  fi
  echo "Credential: ${token_source}; accepted by GitHub (HTTP 200). Value not shown." >&2

  mkdir -p "${cache_dir}"

  if [ "{{dry_run}}" = "true" ]; then
    echo "Dry run: renovate --platform=local -- lookups only; this platform cannot" >&2
    echo "create branches, commits, PRs or issues. Token is read authority only." >&2
    echo "Cache: ${cache_dir} (gitignored)." >&2

    if [ -n "${LOG_LEVEL:-}" ]; then
      echo "LOG_LEVEL=${LOG_LEVEL} is set: streaming renovate's raw log." >&2
      GITHUB_COM_TOKEN="${token}" \
      RENOVATE_CACHE_DIR="${cache_dir}" \
      LOG_LEVEL="${LOG_LEVEL}" \
        renovate --platform=local
      exit 0
    fi

    json="$(just _json-cmd)"
    raw="$(mktemp -t renovate-run.XXXXXX)"
    echo "Raw log: ${raw} (re-run with LOG_LEVEL=debug to stream it instead)." >&2
    GITHUB_COM_TOKEN="${token}" \
    RENOVATE_CACHE_DIR="${cache_dir}" \
    LOG_LEVEL=debug \
    LOG_FORMAT=json \
      renovate --platform=local > "${raw}"

    rows="$(mktemp -t renovate-rows.XXXXXX)"
    "${json}" -r '
      select(.msg == "packageFiles with updates")
      | .config
      | to_entries[]
      | .key as $manager
      | .value[]
      | .deps[]
      | select(.skipReason == null)
      | [ $manager,
          (.depName // .packageName // "?"),
          (.currentValue // .currentDigest // "-"),
          ( if (.updates | length) == 0 then "-"
            else [ .updates[]
                   | ((.newValue // .newDigest // "?") + " (" + (.updateType // "?") + ")") ]
                 | join(", ")
            end )
        ]
      | @tsv
    ' "${raw}" > "${rows}"

    if [ ! -s "${rows}" ]; then
      echo "error: renovate produced no 'packageFiles with updates' record." >&2
      echo "       The run may have failed; inspect ${raw}." >&2
      exit 1
    fi

    echo ""
    echo "== renovate dry run: dependencies seen and updates proposed =="
    awk -F'\t' '
      {
        mgr[NR] = $1; dep[NR] = $2; cur[NR] = $3; prop[NR] = $4; n = NR
        if (length($2) > w1) w1 = length($2)
        if (length($3) > w2) w2 = length($3)
        if ($4 != "-") upd++
        if (!($1 in seen)) { seen[$1] = 1; order[++groups] = $1 }
      }
      END {
        fmt = "  %-" w1 "s  %-" w2 "s  %s\n"
        for (g = 1; g <= groups; g++) {
          printf "\n-- %s --\n", order[g]
          printf fmt, "depName", "currentValue", "proposed"
          for (i = 1; i <= n; i++) if (mgr[i] == order[g]) printf fmt, dep[i], cur[i], prop[i]
        }
        printf "\n%d versioned dependencies, %d with a proposed update.\n", n, upd
      }
    ' "${rows}"
    echo "Nothing was written to the repository."
  else
    if [ ! -t 0 ]; then
      echo "error: a real run requires an interactive terminal for confirmation." >&2
      echo "       Refusing to run non-interactively. Nothing was done." >&2
      exit 1
    fi
    echo "REAL RUN against ${repo} as the owner of the credential above." >&2
    echo "This PUSHES BRANCHES, opens/updates/closes PULL REQUESTS and edits the" >&2
    echo "dependency dashboard issue on the real repository. The hosted Renovate" >&2
    echo "app normally owns this; a local run competes with it." >&2
    printf 'Type the repository slug to proceed (anything else aborts): ' >&2
    read -r confirmation
    if [ "${confirmation}" != "${repo}" ]; then
      echo "Aborted; renovate was not started and nothing was written." >&2
      exit 1
    fi
    RENOVATE_TOKEN="${token}" \
    RENOVATE_CACHE_DIR="${cache_dir}" \
      renovate --platform=github "${repo}"
  fi

## sops

# Re-apply .sops.yaml's creation rules to every file in the legacy secrets/ tree
# (sops updatekeys). Run after changing an anchor or a rule's recipients; then
# `sops rotate --in-place` any file that lost a recipient. Clan's own sops store
# (sops/, vars/) is maintained with clan commands, not this recipe.
[group('sops')]
update-all-keys:
  fd -e yaml -e json -e enc . secrets/ -x sops updatekeys -y {}

# Provision a bridge secret for NixOS HM key delivery.
# The age private key exists only in the pipe into sops; only ciphertext is
# written, first to a temporary file and then moved onto the target, so a
# failure leaves the previous target untouched and no plaintext on disk.
# Usage: just provision-bridge-key <sops-identity> [bw-item-name]
# Examples:
#   just provision-bridge-key raquel              -> looks up sops-raquel-user-ssh
#   just provision-bridge-key crs58 sops-admin-user-ssh  -> uses explicit item name
[group('sops')]
provision-bridge-key identity bw_item=("sops-" + identity + "-user-ssh"):
  #!/usr/bin/env bash
  set -euo pipefail

  if ! command -v bw &>/dev/null; then
    echo "Error: bw (Bitwarden CLI) not found in PATH" >&2
    exit 1
  fi

  if [ -z "${BW_SESSION:-}" ]; then
    echo "Error: BW_SESSION not set. Run:" >&2
    echo "  bw login          # if not logged in" >&2
    echo "  export BW_SESSION=\$(bw unlock --raw)" >&2
    exit 1
  fi

  mkdir -p secrets/bridge
  target="secrets/bridge/{{identity}}-age-key.enc"
  tmp=$(mktemp)
  trap 'rm -f "$tmp"' EXIT

  echo "Encrypting the age key derived from Bitwarden item {{bw_item}} to the bridge recipients..."
  bw get item "{{bw_item}}" 2>/dev/null \
    | jq -er '.sshKey.privateKey' \
    | ssh-to-age -private-key \
    | sops encrypt --filename-override "$target" --input-type binary --output-type binary /dev/stdin \
    > "$tmp"

  if ! jq -e '.sops.age | length > 0' "$tmp" >/dev/null 2>&1; then
    echo "Error: sops produced no encrypted envelope; $target left unchanged" >&2
    exit 1
  fi
  mv "$tmp" "$target"

  echo "Bridge secret written to: $target"
  echo ""
  echo "Corresponding age public key:"
  bw get item "{{bw_item}}" 2>/dev/null \
    | jq -r '.sshKey.publicKey' \
    | ssh-to-age

# Load SOPS launchd agent for standalone home-manager (darwin only, one-time setup)
[group('sops')]
sops-load-agent:
  #!/usr/bin/env bash
  set -euo pipefail

  if [[ "$OSTYPE" != "darwin"* ]]; then
    echo "⚠️  This command is only needed on macOS (darwin)"
    echo "   Linux uses systemd instead of launchd"
    exit 0
  fi

  PLIST="$HOME/Library/LaunchAgents/org.nix-community.home.sops-nix.plist"

  if [ ! -f "$PLIST" ]; then
    echo "⊘ SOPS plist not found: $PLIST"
    echo "   Run 'just activate' first to create the plist"
    exit 1
  fi

  if launchctl list | grep -q "org.nix-community.home.sops-nix"; then
    echo "✓ SOPS agent already loaded"
    echo "  Secrets directory: ~/.config/sops-nix/secrets/"
    exit 0
  fi

  echo "Loading SOPS launchd agent..."
  launchctl load "$PLIST"

  sleep 1

  if launchctl list | grep -q "org.nix-community.home.sops-nix"; then
    echo "✓ SOPS agent loaded successfully"
    echo "  Secrets directory: ~/.config/sops-nix/secrets/"
    echo ""
    echo "  The agent will:"
    echo "  • Persist across reboots (plist in ~/Library/LaunchAgents)"
    echo "  • Automatically decrypt and deploy secrets"
    echo "  • Create symlinks from module paths to secrets directory"
  else
    echo "⊘ Failed to load SOPS agent"
    exit 1
  fi
