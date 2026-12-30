# The body of checks.x86_64-linux.vanixiets-activate-record.
#   record.sh <vanixiets-activate.sh> <fleet_converge_gate.py>
# Runs the program on a stand-in Mac and reads the record it leaves with the
# gate's own functions. nix, sudo, uname and comin-idle-wait are stand-ins;
# git and deploy-record-append are real. A repository that holds the flake in
# a folder is activated; the servers' source is another one, with the folder's
# history under other commit ids, one landed commit behind.
set -uo pipefail
program=$1 gate=$2
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
cd "$t"
export HOME=$t GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$t/gitconfig
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
git config --global init.defaultBranch main
git config --global advice.detachedHead false
git config --global uploadpack.allowFilter true

mkdir bin
stub() { printf '#!%s\n%s\n' "$BASH" "$2" >"bin/$1" && chmod +x "bin/$1"; }
stub sudo 'exec "$@"'
stub uname 'case $1 in -s) echo Darwin ;; -n) echo mac.local ;; esac'
stub comin-idle-wait 'echo waited >>"$t/log"; [ ! -e "$t/busy" ] || { echo "comin is busy"; exit 4; }'
# The system is named by the flake's file; an activation writes its line as
# the system's activation does.
stub nix '
shift
flake=$(printf "%s\n" "$@" | grep "#")
flake=${flake%%#*}
[ "$1" != run ] || flake=$5
[ ! -d "$flake" ] || [ ! -e "$flake/system" ] || system=/nix/store/$(cat "$flake/system")
case $1 in
  build) echo "$system" ;;
  eval)
    # As nix does, #lib gives nixpkgs own lib, which has none of the attributes.
    [ "${3#*#}" = .lib ] || { echo "stub nix: $3 is not the lib of the flake" >&2; exit 1; }
    echo "{\"by\":\"ada\",\"cominWait\":1,\"probeTimeout\":1}"
    ;;
  run)
    echo "ran $*" >>"$t/log"
    [ ! -e "$t/declined" ] && [ "$6" != --dry ] || exit 0
    "$VANIXIETS_ACTIVATE_APPEND" --file "$VANIXIETS_ACTIVATE_RECORD" "{\"host\":\"mac\",\"kind\":\"activation\",\"closure\":\"$system\"}"
    [ ! -e "$t/fails" ] || exit 3
    ;;
esac'
export t PATH=$t/bin:$PATH
VANIXIETS_ACTIVATE_APPEND=$(command -v deploy-record-append)
export VANIXIETS_ACTIVATE_APPEND VANIXIETS_ACTIVATE_RECORD=$t/record VANIXIETS_ACTIVATE_BREW=$t/none
export VANIXIETS_ACTIVATE_SOURCE=file://$t/source

# The holding repository: old, base and landed on main, only the first two of
# them in the source; feature is not on main.
git init -q holder
mkdir -p holder/platform/v/modules/lib
touch holder/platform/v/modules/lib/_fleet-source.nix
git init -q source
land() {
  echo "$1" >holder/platform/v/system && git -C holder add -A && git -C holder commit -qm "$1"
}
publish() {
  local parent
  parent=$(git -C source rev-parse -q --verify HEAD)
  git -C source fetch -q "$t/holder" HEAD
  git -C source update-ref HEAD "$(git -C source commit-tree ${parent:+-p "$parent"} -m "$1" "FETCH_HEAD:platform/v")"
  git -C source rev-parse HEAD
}
land old && old=$(publish old)
floor=$(git -C holder rev-parse HEAD)
land base && base=$(publish base)
echo other >holder/other && git -C holder add -A && git -C holder commit -qm "beside the flake"
export VANIXIETS_ACTIVATE_FLOOR=$floor
git clone -q --bare holder origin
git -C holder remote add origin "$t/origin"
git -C holder fetch -q origin

cat >read.py <<'PY'
import importlib.util
import sys
from datetime import datetime, timezone

spec = importlib.util.spec_from_file_location("gate", sys.argv[1])
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
entries = gate.read_record(gate.read_lines(sys.argv[2]))
hold = gate.active_hold(entries, datetime.now(timezone.utc))
print(gate.attributed_commit(entries), hold and hold["commit"])
PY

failures=0
fail() { echo "FAIL: $*"; sed 's/^/  /' "$t/out" "$t/record" 2>/dev/null; failures=$((failures + 1)); }
# run <args>: the program, in the flake's folder.
run() {
  : >"$t/log"
  status=0
  (cd holder/platform/v && bash -o errexit -o nounset -o pipefail "$program" "$@") >"$t/out" 2>&1 || status=$?
}
# is <case> <attributed commit> <commit of the active hold>
is() {
  local got
  got=$(python3 read.py "$gate" "$t/record")
  [ "$got" = "$2 $3" ] || fail "$1: the gate reads $got, not $2 $3"
}
again() { rm -f record* busy declined fails; git -C holder reset -q --hard "${1:-origin/main}"; }

suite() {
  failures=0
  again
  run auto --main
  [ "$status" = 0 ] || fail "main: exit $status"
  is main "$base" None
  grep -qx waited log || fail "main: comin was not waited for"

  # A clean checkout of that commit is that commit.
  again
  run auto
  is checkout "$base" None

  # A changed file is held at the commit it was changed from; main ends that.
  again
  echo changed >holder/platform/v/system
  run auto
  is changed "$base" "$base"
  git -C holder reset -q --hard origin/main
  run auto --main
  is changed-then-main "$base" None

  # What landed and the source lacks, or did not land, is held at the newest
  # commit the source has of it.
  again
  land unpublished
  run auto
  is unpublished "$base" "$base"
  again "$floor"
  land feature
  run auto
  is feature "$old" "$old"

  # Without the source nothing is attributed, and the Mac is held.
  again
  mv source away
  run auto --main
  is offline None "$(git -C holder rev-parse origin/main)"
  mv away source

  # Nothing activated: the hold is released and attributes nothing.
  again
  touch declined
  run auto --main
  is declined None None
  again
  touch busy
  run auto --main
  [ "$status" = 4 ] || fail "busy: exit $status, not 4"
  ! grep -q ran log || fail "busy: activated"
  is busy None None

  # A failed run that recorded its activation keeps its status.
  again
  touch fails
  run auto --main
  [ "$status" = 3 ] || fail "fails: exit $status, not 3"

  # A preview and another host write nothing.
  again
  run auto --main --dry
  [ ! -e record ] || fail "dry: a line was written"
  run darwin elsewhere --main
  [ "$(jq -r .kind record)" = activation ] || fail "elsewhere: a hold was written"
}

suite
[ "$failures" = 0 ] || { echo "the program fails $failures cases"; exit 1; }
echo "the program passes every case"

original=$program
# mutant <name> <sed program>: fails at least one case.
mutant() {
  program=$t/$1.sh
  sed "$2" "$original" >"$program"
  ! cmp -s "$original" "$program" || { echo "FAIL: $1 is the program itself"; exit 1; }
  suite >"$t/$1.log"
  [ "$failures" != 0 ] || { echo "FAIL: $1 passes every case"; exit 1; }
  echo "$1: fails $failures cases"
}
mutant mutant-changed-is-main 's/|| changed=true/|| changed=false/'
mutant mutant-own-id 's/--arg commit "\${base:-\$commit}"/--arg commit "$commit"/'
mutant mutant-never-held 's/^  if \[ "\$on_main" = true \] .*; then$/  if true; then/'
mutant mutant-keeps-earlier 's/^    \[ -z "\$id" \] ||.*$/    :/'
mutant mutant-no-wait 's/ bash -c)" || status=\$?$/ bash -c)" || true/'
