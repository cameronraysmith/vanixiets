# Build, evaluate and preview the flake's checks and configurations, in the
# working copy of the current directory. The justfile's check recipes run these
# subcommands with their parameters in order.

usage() {
  cat <<'EOF'
usage: vanixiets-check <subcommand> [arguments]

  fast [nom] [push] [system] [remote]
      build checks.<system> through nix-fast-build, skipping cached derivations;
      nom auto|on|off (default auto), push off|on (default off), system (default
      the native one), remote magnetite|pyrite (default magnetite)
  ifd [systems] [workers] [mem]
      evaluate every check of the space-separated systems (default every
      system the flake publishes checks for) with import-from-derivation
      disallowed; workers default 4, mem (MiB per worker) default 4096
  uncached <config>
      list what `nix build .#<config>` would build and fetch
  uncached-machine <hostname>
      uncached for the host's system configuration, its class read from
      flake.lib.hosts
  identity [systems] [rev] [workers] [evaluators]
      check at rev that the alternative evaluator iets produces the same
      derivations as stock nix-eval-jobs and nix, with rev's own checks; rev
      is required in a jj checkout and defaults to HEAD in a plain git clone;
      systems default "x86_64-linux aarch64-darwin", workers 2, evaluators
      commit|path (default commit)
  flake
      nix flake check -L --show-trace
EOF
}

# Every lane evaluates with the evaluating host's nix-eval-jobs, which its memory
# in flake.lib.hosts makes iets (bounded in workers and, on Linux, per-worker
# memory, with nix-eval-jobs-stock beside it) or stock (modules/lib/README.md,
# Evaluators). A local evaluation says which it used; a remote one names only the
# host.
#
# The native system builds locally into the local store. Any other system is
# routed with --remote <host> --no-download, so the remote store is populated and
# the local store does not stage another platform's closure. --remote runs the
# remote host's nix-eval-jobs over ssh, from the ssh user's PATH, ignoring
# --nix-eval-jobs. Both remotes put an evaluation-lock wrapper first on PATH
# (services.nixEvalLock), because two concurrent evaluations exhaust a host's
# memory. This run therefore waits behind nixbot or another evaluation, printing
# "nix-eval-jobs: waiting for the host evaluation lock held by ..." every 30 s.
# The remote is validated on every run, so a typo fails before anything is
# evaluated. pyrite is a 15.5 GiB laptop that also runs the desktop and the
# omnigent workers, hence its 2 workers and 2048 MiB.
#
# Only the remote lane gets --retries 2: --remote opens one ssh connection per
# build, and a dropped handshake (magnetite's sshd MaxStartups) exits 255 and reds
# a check whose package is not at fault. Retrying local builds would hide a flaky
# check instead.
#
# The local lane passes the host's nix-eval-jobs as --nix-eval-jobs because
# nix-fast-build puts stock nix-eval-jobs first on its own PATH. --eval-workers 4
# reduces SQLite eval-cache contention, harmless but noisy at the default of one
# per CPU. --skip-cached leaves derivations already in the binary cache unbuilt;
# no out-links are created.
#
# nom=off passes --no-nom, which since nix-fast-build 2.0 selects the
# non-interactive per-build log renderer; auto picks it when stdout is not a TTY.
# push=on uploads built paths to the niks3 server (the niks3 client reads its
# token from ~/.config/niks3/auth-token). It stays opt-in on every lane, since
# whether a build is worth publishing is a judgement, and forgetting costs only
# the upload of outputs still in the store.
fast() {
  local nom=${1-auto} push=${2-off} system=${3-} remote=${4-magnetite}
  local native evaluator kind
  local -a remotehostflags nomflags=() pushflags=() targetflags
  case "$remote" in
    magnetite) remotehostflags=(--remote "magnetite.$FLEET_DOMAIN" --eval-workers 4) ;;
    pyrite) remotehostflags=(--remote "pyrite.$FLEET_DOMAIN" --eval-workers 2 --eval-max-memory-size 2048) ;;
    *)
      echo "remote must be magnetite|pyrite (got '$remote')" >&2
      exit 1
      ;;
  esac
  case "$nom" in
    auto) if [ ! -t 1 ]; then nomflags=(--no-nom); fi ;;
    on) ;;
    off) nomflags=(--no-nom) ;;
    *)
      echo "nom must be auto|on|off" >&2
      exit 1
      ;;
  esac
  if [ "$push" = on ]; then
    pushflags=(--niks3-server https://niks3.scientistexperience.net)
  fi
  native=$(nix eval --impure --raw --expr 'builtins.currentSystem')
  [ -n "$system" ] || system=$native
  if [ "$system" = "$native" ]; then
    evaluator=$(command -v nix-eval-jobs)
    targetflags=(--eval-workers 4 --nix-eval-jobs "$evaluator")
    if command -v nix-eval-jobs-stock >/dev/null; then kind=iets; else kind=stock; fi
    echo "check-fast: evaluating locally with $kind ($evaluator)" >&2
  else
    targetflags=("${remotehostflags[@]}" --no-download --retries 2)
    echo "check-fast: evaluating on $remote with its nix-eval-jobs" >&2
  fi
  nix-fast-build "${nomflags[@]}" "${pushflags[@]}" "${targetflags[@]}" \
    --option accept-flake-config true \
    --skip-cached \
    --flake ".#checks.$system"
}

# The check set covers every nixos, darwin and home configuration. iets refuses
# import-from-derivation unconditionally, so its verdict is the same as stock's
# with the option off; on magnetite and pyrite the evaluation waits on the host's
# evaluation lock.
out=""
ifd() {
  local systems=${1:-} workers=${2-4} mem=${3-4096}
  [ -n "$systems" ] || systems=$(nix eval --json .#checks --apply builtins.attrNames | jq -r 'join(" ")')
  local evaluator=nix-eval-jobs kind system status failed=0
  local -a system_list
  read -ra system_list <<<"$systems"
  if command -v nix-eval-jobs-stock >/dev/null; then kind=iets; else kind=stock; fi
  echo "check-ifd: evaluating with $kind ($(command -v "$evaluator"))" >&2
  out=$(mktemp)
  trap 'rm -f "$out"' EXIT
  for system in "${system_list[@]}"; do
    status=0
    "$evaluator" \
      --flake ".#checks.$system" \
      --force-recurse \
      --workers "$workers" --max-memory-size "$mem" \
      --option allow-import-from-derivation false \
      --option eval-cache false \
      --option accept-flake-config true \
      >"$out" || status=$?
    if jq -e -s 'any(.[]; .error != null)' "$out" >/dev/null; then
      jq -r --arg system "$system" -f "$VANIXIETS_CHECK_IFD_JQ" "$out" >&2
      failed=1
    elif [ "$status" -ne 0 ]; then
      echo "checks.$system: $evaluator exited $status" >&2
      failed=1
    else
      echo "checks.$system: $(wc -l <"$out" | tr -d ' ') attributes evaluated with import-from-derivation disallowed"
    fi
  done
  return "$failed"
}

uncached() {
  local config=${1:?usage: vanixiets-check uncached <config>}
  local output
  output=$(nix build ".#$config" --dry-run 2>&1)
  if ! grep -q 'will be built' <<<"$output"; then
    echo "all derivations cached"
  else
    grep 'will be built' <<<"$output"
    grep '\.drv$' <<<"$output" | sed 's|.*/[a-z0-9]*-||; s|\.drv$||'
  fi
  if grep -q 'will be fetched' <<<"$output"; then
    echo ""
    grep 'will be fetched' <<<"$output"
    grep -A9999 'will be fetched' <<<"$output" | tail -n+2 | sed 's|.*/[a-z0-9]*-||'
  fi
}

uncached_machine() {
  local hostname=${1:?usage: vanixiets-check uncached-machine <hostname>}
  local class
  class=$(nix --accept-flake-config eval --raw .#lib.hosts --apply "hosts: (hosts.\"$hostname\" or { class = \"\"; }).class")
  case "$class" in
    darwin)
      uncached "darwinConfigurations.$hostname.system"
      return
      ;;
    nixos)
      uncached "nixosConfigurations.$hostname.config.system.build.toplevel"
      return
      ;;
    "") echo "unknown hostname: $hostname is not in flake.lib.hosts" >&2 ;;
    *) echo "$hostname is a $class host and has no system configuration" >&2 ;;
  esac
  nix --accept-flake-config eval --raw .#lib.hosts --apply 'hosts: builtins.concatStringsSep "" (map (class: class + ": " + toString (builtins.filter (n: (builtins.getAttr n hosts).class == class) (builtins.attrNames hosts)) + "\n") [ "darwin" "nixos" ])' >&2
  exit 1
}

# Stock nix-eval-jobs against iets over checks.<system>
# (modules/apps/nix-eval-jobs-identity.nix), then stock nix against iets' classic
# mode over every host system, home and the default devShell
# (modules/apps/nix-classic-identity.nix). Both apps run from rev's commit through
# a git+file flake reference, so the oracle is the checked tree's and no
# working-copy file is evaluated. rev is required in a jj checkout, whose git
# HEAD is the working-copy commit's parent (in a shared checkout, the join of
# every session's chains); a plain git clone defaults it to HEAD. evaluators=path
# runs the deployed evaluators from PATH instead of building them from rev. Both
# oracles run even when the first fails; any difference fails.
identity() {
  local systems=${1-"x86_64-linux aarch64-darwin"} rev=${2-} workers=${3-2} evaluators=${4-commit}
  local failed=0 repo sha
  local -a system_list
  read -ra system_list <<<"$systems"
  repo=$(vanixiets-root)
  if [ -z "$rev" ]; then
    if [ -d "$(git -C "$repo" rev-parse --show-toplevel)/.jj" ]; then
      echo "identity: pass the commit to check (for example a change's commit id or origin/main)" >&2
      return 1
    fi
    rev=HEAD
  fi
  if ! sha=$(git -C "$repo" rev-parse --verify --quiet "$rev^{commit}"); then
    echo "identity: $rev is not a commit in $repo; fetch it first (git fetch origin <branch>)" >&2
    return 1
  fi
  nix run --accept-flake-config "$repo?rev=$sha#nix-eval-jobs-identity" -- --rev "$sha" --evaluators "$evaluators" --workers "$workers" "${system_list[@]}" || failed=1
  nix run --accept-flake-config "$repo?rev=$sha#nix-classic-identity" -- --rev "$sha" || failed=1
  return "$failed"
}

flake() {
  echo "Running nix flake check..."
  nix --accept-flake-config flake check -L --show-trace
}

if [ "$#" -eq 0 ]; then
  usage >&2
  exit 2
fi
subcommand=$1
shift
case "$subcommand" in
  fast) fast "$@" ;;
  ifd) ifd "$@" ;;
  uncached) uncached "$@" ;;
  uncached-machine) uncached_machine "$@" ;;
  identity) identity "$@" ;;
  flake) flake ;;
  -h | --help) usage ;;
  *)
    echo "vanixiets-check: unknown subcommand '$subcommand'" >&2
    usage >&2
    exit 2
    ;;
esac
