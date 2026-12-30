# Runs terraform-from-main on a checkout and its origin, with a stand-in for
# OpenTofu.
set -euo pipefail
cd "$(mktemp -d)"
root=$PWD
export HOME=/nonexistent XDG_STATE_HOME=$root/state GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=$root/gitconfig
ssh-keygen -q -t ed25519 -N "" -f "$root/key"
git config --global user.name Test
git config --global user.email test@example.org
git config --global gpg.format ssh
git config --global user.signingkey "$root/key"
git config --global init.defaultBranch main

git init -q --bare origin
git clone -q origin checkout 2>/dev/null
mkdir -p checkout/part/terraform
cd checkout/part
envelope='{"serial": 5, "lineage": "one", "meta": {}, "encryption_version": "v0", "encrypted_data": "a"}'
echo "$envelope" >terraform/terraform.tfstate
echo "$envelope" >terraform/terraform.tfstate.backup
git add . && git commit -qm first && git push -q origin main

# Stands in for nix and says how it was called.
mkdir "$root/bin"
printf '#!%s\necho "nix $*"\n' "$BASH" >"$root/bin/nix"
chmod +x "$root/bin/nix"
export PATH=$root/bin:$PATH

fail() {
  echo "FAILED: $*" >&2
  sed 's/^/  | /' "$root/said" >&2
  exit 1
}
main() { git ls-remote origin refs/heads/main | cut -f1; }
# run <program> <expected status> <expected text> <arguments>
run() {
  local program=$1 status=$2 text=$3 got=0
  shift 3
  "$program" "$(main)" "$@" >"$root/said" 2>&1 || got=$?
  [ "$got" = "$status" ] || fail "$* ended with $got, not $status"
  grep -qF -- "$text" "$root/said" || fail "$* does not say: $text"
}
move() { git commit -q --allow-empty -m "$1" && git push -q origin main; }
newest() { git for-each-ref --format='%(refname:short)' 'refs/heads/terraform-state-*'; }
land() { git merge -q --no-edit "$(newest)" && git push -q origin main; }

run "$PROGRAM" 1 "there is no plan" apply
run "$PROGRAM" 0 "serial 5" state

# What lies in the checkout and is not on main counts for nothing.
echo '{"serial": 99}' >terraform/terraform.tfstate
echo staged >other && git add other
before=$(git rev-parse HEAD; git status --porcelain; git ls-files -s | sha256sum)
run "$PROGRAM" 0 "its state, serial 5" plan
run "$PROGRAM" 0 "Applied." apply
[ "$(git rev-parse HEAD; git status --porcelain; git ls-files -s | sha256sum)" = "$before" ] || fail "the checkout is not as it was"
[ ! -e "$XDG_STATE_HOME/terraform-from-main/work" ] || fail "an apply leaves its folder"
branch=$(newest)
! git diff --name-only main "$branch" | grep -qv '^part/terraform/terraform\.tfstate' || fail "the state's commit holds more than the state"
[ "$(git show "$branch:part/terraform/terraform.tfstate" | jq .serial)" = 6 ] || fail "the commit has not the new state"
git cat-file commit "$branch" | grep -q '^gpgsig ' || fail "the state's commit is not signed"
git restore terraform && git rm -qf --cached other && rm other

# Until that state is on main, nothing runs, also when main moves.
run "$PROGRAM" 1 "not on main yet" plan
move meanwhile
run "$PROGRAM" 1 "not on main yet" plan
cp -r "$XDG_STATE_HOME" "$root/saved"
run "$WITHOUT_LANDED" 0 "serial 5" plan
rm -rf "$XDG_STATE_HOME" && mv "$root/saved" "$XDG_STATE_HOME"
land
run "$PROGRAM" 0 "its state, serial 6" plan
[ -z "$(newest)" ] || fail "the branch stays after its state is on main"

# A plan is good for its commit alone.
move after-the-plan
run "$PROGRAM" 1 "since the plan" apply

# Where the checkout knows an older main only, the program of the newest runs.
old=$(main)
move once-more
got=$("$PROGRAM" "$old" plan -flag 2>&1) || true
[ "$got" = "nix --accept-flake-config run git+file://$(git rev-parse --show-toplevel)?dir=part&rev=$(main)#terraform -- $(main) plan -flag" ] \
  || { echo "$got" >"$root/said" && fail "an old commit of main does not lead to the newest"; }
got=$("$WITHOUT_NEWEST" "$old" plan 2>&1) || true
grep -qF "This is the plan of main ${old:0:12}" <<<"$got" || fail "the control without newest does not plan the old commit"

# An apply that changed nothing can be repeated; one that ended halfway leaves
# its state all the same.
run "$PROGRAM" 0 "This is the plan" plan
STANDIN="not at all" run "$PROGRAM" 7 "the plan is still there" apply
[ -z "$(newest)" ] || fail "a state is committed that did not change"
STANDIN=halfway run "$PROGRAM" 8 "part of it was done" apply
! grep -q "Applied" "$root/said" || fail "an apply that failed says Applied"
run "$PROGRAM" 1 "not on main yet" plan
land

# A state whose commit could not be made is kept, and the next run commits it.
run "$PROGRAM" 0 "its state, serial 7" plan
mv "$root/key" "$root/key.away"
run "$PROGRAM" 1 "was not signed" apply
run "$PROGRAM" 1 "was not signed" plan
mv "$root/key.away" "$root/key"
cp -r "$XDG_STATE_HOME" "$root/saved"
run "$WITHOUT_KEEP" 0 "serial 7" plan
rm -rf "$XDG_STATE_HOME" && mv "$root/saved" "$XDG_STATE_HOME"
run "$PROGRAM" 1 "not on main yet" plan
[ "$(git show "$(newest):part/terraform/terraform.tfstate" | jq .serial)" = 8 ] || fail "the state was lost"
land

# A state that OpenTofu could not write is taken from the file it left.
run "$PROGRAM" 0 "its state, serial 8" plan
cp -r "$XDG_STATE_HOME" "$root/saved"
STANDIN=unwritten run "$WITHOUT_RECOVER" 6 "changed nothing" apply
rm -rf "$XDG_STATE_HOME" && mv "$root/saved" "$XDG_STATE_HOME"
STANDIN=unwritten run "$PROGRAM" 6 "part of it was done" apply
[ "$(git show "$(newest):part/terraform/terraform.tfstate" | jq .serial)" = 9 ] || fail "the state that could not be written was lost"
run "$PROGRAM" 1 "not on main yet" plan
land

# One that does not follow the state it began with stops everything and stays.
run "$PROGRAM" 0 "its state, serial 9" plan
STANDIN=strange run "$PROGRAM" 1 "does not follow the state" apply
run "$PROGRAM" 1 "does not follow the state" plan
run "$PROGRAM" 1 "does not follow the state" apply
[ "$(jq -r .lineage "$XDG_STATE_HOME/terraform-from-main/work/errored.tfstate")" = another ] || fail "the file that was left is gone"
rm "$XDG_STATE_HOME/terraform-from-main/work/errored.tfstate"

# Broken off before the folder was ready, a run is no obstacle to the next.
rm -rf "$XDG_STATE_HOME/terraform-from-main" && mkdir -p "$XDG_STATE_HOME/terraform-from-main/work"

# A state in the clear is never committed.
run "$PROGRAM" 0 "its state, serial 9" plan
STANDIN=plain run "$PROGRAM" 1 "is not an encrypted state" apply
[ -z "$(newest)" ] || fail "a state in the clear is committed"
echo "all as it should be"
