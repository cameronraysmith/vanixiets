# One sandbox profile's setup step. sandbox-setup.nix defines R, C, S and K
# from lib/caches.nix above this text, the profile's A (activation package
# attribute), L (log directory), U (activating user), H (its home), W (its
# dev shells) and N (its Claude Code settings file, if any), warm_dev_shells
# from sandbox-setup-warm.sh and session_start_notice from
# sandbox-setup-notice.sh.
# Three stages, composed at the bottom: choose the closure (the pinned path, or
# main's newest published one), realise it without building, and activate it
# unless it is already current. One marker in setup.log records their results,
# and is setup.log's last line, which the session hooks read. With N set, the
# session's notice is then written or removed by that marker. Then the dev
# shell warm-up starts in the clone SANDBOX_CLONE names, if any, and the
# script always exits 0: a failing setup step stops the session.

# One word each: the Q97 probe saw an unquoted list split into arguments.
O=(--option substituters "${S[*]}" --option trusted-public-keys "${K[*]}" --option accept-flake-config false)

# Prints one outcome and writes nothing but run.log:
#   pinned <path> | tracked <path> <rev> <dist> <tip> <skips> | none <tip> <skips>
# Without a pin it walks main's 5 newest first-parent commits from the tip, for
# at most about 300 s, and takes the first whose activation package evaluates and
# whose narinfo the fleet cache serves; each skip is <rev>:eval/<code>,
# <rev>:narinfo or <rev>:budget.
choose() {
  local pin=$1 deadline tip=none skips='' i=0 d c p left
  if [ -n "$pin" ]; then
    echo "pinned $pin"
    return
  fi
  deadline=$(($(date +%s) + 300))
  d=$(mktemp -d)
  # main's 5 newest commit objects only; the plain shallow clone if the filter is refused.
  timeout 60 git clone -q --bare --depth 5 --filter=tree:0 --single-branch -b main "$R" "$d" >>"$L/run.log" 2>&1 ||
    timeout 120 git clone -q --bare --depth 5 --single-branch -b main "$R" "$d" >>"$L/run.log" 2>&1
  for c in $(git -C "$d" rev-list --first-parent -n 5 main 2>>"$L/run.log"); do
    [ "$i" = 0 ] && tip=$c
    i=$((i + 1))
    left=$((deadline - $(date +%s)))
    [ "$left" -gt 0 ] || { skips="$skips,${c:0:12}:budget"; break; }
    p=$(timeout "$left" nix eval --raw "${O[@]}" "git+$R?rev=$c&shallow=1#$A" 2>>"$L/run.log") ||
      { skips="$skips,${c:0:12}:eval/$?"; continue; }
    if nix path-info --store "$C" --option narinfo-cache-negative-ttl 0 "$p" >/dev/null 2>>"$L/run.log"; then
      rm -rf "$d"
      echo "tracked $p $c $((i - 1)) $tip ${skips:-,}"
      return
    fi
    skips="$skips,${c:0:12}:narinfo"
  done
  rm -rf "$d"
  echo "none $tip ${skips:-,}"
}

# Fetches a closure from the two caches and returns the realise's code; a path
# neither cache serves fails instead of building (--max-jobs 0).
realise() {
  timeout 600 nix-store -r "$1" --max-jobs 0 --option builders '' "${O[@]}" >>"$L/run.log" 2>&1
}

# Prints skipped (no path), current (already the current generation, so a second
# setup run on first use leaves $H alone, A171) or the activation's code.
activate() {
  if [ -z "$1" ]; then
    echo skipped
  elif [ "$(readlink -f "$H/.local/state/home-manager/gcroots/current-home")" = "$1" ]; then
    echo current
  else
    USER=$U HOME=$H timeout 240 "$1/activate" >>"$L/run.log" 2>&1
    echo $?
  fi
}

mkdir -p "$L"
b0=$(notice_bytes "$L/run.log")
t0=$(date +%s)
read -r mode path f2 f3 f4 f5 <<<"$(choose "${1:-}")"
case $mode in
  pinned) rev=none dist=none tip=none skips=, ;;
  tracked) rev=$f2 dist=$f3 tip=$f4 skips=$f5 ;;
  *) mode=none tip=${path:-none} skips=${f2:-,} path='' rev=none dist=none ;;
esac
t1=$(date +%s) rr=skipped ready=''
if [ -n "$path" ]; then
  realise "$path"
  rr=$?
  [ "$rr" = 0 ] && ready=$path
fi
t2=$(date +%s)
ar=$(activate "$ready")
t3=$(date +%s)
marker="$(date -u +%FT%TZ) mode=$mode tip=$tip rev=$rev dist=$dist skip=${skips#,} select=$((t1 - t0))s"
marker="$marker realise=$rr/$((t2 - t1))s activate=$ar/$((t3 - t2))s nix=$(nix-store --version | awk '{print $NF}') P=${path:-none}"
echo "$marker" >>"$L/setup.log"
[ -z "$N" ] || session_start_notice "$N" "$marker" "$(notice_kind "$H")" "$(notice_error "$L/run.log" "$b0")" "$L"
warm_dev_shells "${SANDBOX_CLONE:-}" "${W[@]}"
exit 0
