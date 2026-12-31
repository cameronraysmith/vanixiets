# Plan and apply the cloud resources as they stand on main.
#
#   terraform-from-main <commit of main> plan [<arguments for tofu plan>]
#   terraform-from-main <commit of main> apply [<arguments for tofu apply>]
#   terraform-from-main <commit of main> state
#
# Runs in the directory of a checkout that holds terraform/. The checkout may
# hold anybody's unfinished edits, so OpenTofu reads nothing from its files: this
# program and the configuration were built from <commit of main>, and the state
# is read from that commit. The checkout gets one thing, a branch with the state
# that an apply left. The install of a new machine is the exception: clan builds
# the machine from the files of the checkout, and writes there what it finds on
# the machine.
#
# main has to hold the newest state, or a run would make again what exists. So
# nothing runs while the state of the last apply is not on main. Only applies of
# this account on this machine are known here, so all applies happen on one.
#
# What OpenTofu writes lies in a folder of its own, outside every repository.
# The state and the plan in it are encrypted.
refuse() {
  printf 'REFUSED: %s\n' "$1" >&2
  [ $# -eq 1 ] || printf '%s\n' "${@:2}" >&2
  exit 1
}

main=${1:?usage: terraform-from-main <commit of main> plan|apply|state [<arguments>]}
action=${2:?usage: terraform-from-main <commit of main> plan|apply|state [<arguments>]}
shift 2
[ -n "$configuration" ] || refuse "this build holds no configuration; run just terraform $action"

# with-root-key gives its command an empty home and deletes it afterwards. The
# credentials are opened there, but git needs the person's settings, and what
# this program keeps has to last.
person=$(eval "echo ~$(id -un)")
git() { env -u XDG_CONFIG_HOME HOME="$person" git "$@"; }

export CLAN_DIR=$PWD

top=$(git rev-parse --show-toplevel)
dir=$(git rev-parse --show-prefix)
state=${dir}terraform/terraform.tfstate

# Go on with the program of main as origin has it, where the checkout's own
# origin/main is older.
newest() {
  local now
  now=$(git ls-remote --exit-code origin refs/heads/main | cut -f1) || refuse "could not read the branch main from origin"
  [ "$now" != "$main" ] || return 0
  git cat-file -e "$now^{commit}" 2>/dev/null \
    || git -c gc.auto=0 fetch --quiet --no-tags --no-write-fetch-head origin "$now"
  exec nix --accept-flake-config run "git+file://$top?${dir:+dir=${dir%/}&}rev=$now#terraform" -- "$now" "$action" "$@"
}

newest "$@"
cd "$top"

home=${XDG_STATE_HOME:-$person/.local/state}/terraform-from-main
work=$home/work
umask 077
mkdir -p "$home"
exec 9>"$home/lock"
flock -n 9 || refuse "another run is under way"

encrypted() {
  jq -e 'type == "object" and (.encrypted_data | type == "string")
    and (keys - ["encrypted_data", "encryption_version", "lineage", "meta", "serial"] == [])' "$1" >/dev/null 2>&1
}

# Whether the folder holds another state than the one it began with.
changed() {
  [ -e "$home/base" ] && ! git cat-file blob "$(<"$home/base"):$state" | cmp -s - "$work/terraform.tfstate"
}

# When OpenTofu cannot write its state, it leaves errored.tfstate, the only
# record of what it made. Its own advice, tofu state push, refuses that file when
# it is encrypted, so it takes the place of the state here.
recover() {
  local left=$work/errored.tfstate base
  [ -e "$left" ] || return 0
  base=$(<"$home/base")
  if ! encrypted "$left" || ! jq -en --slurpfile left "$left" --slurpfile began <(git cat-file blob "$base:$state") \
    '$left[0].lineage == $began[0].lineage and $left[0].serial > $began[0].serial' >/dev/null; then
    refuse "OpenTofu could not write its state and left $left, which does not follow the state it began with." \
      "It may be the only record of what was made. Nothing runs, and nothing is deleted, while it lies there: have somebody look who knows OpenTofu's state."
  fi
  git cat-file blob "$base:$state" >"$work/began"
  rm -rf "$work/terraform.tfstate.backup"
  mv "$work/began" "$work/terraform.tfstate.backup"
  mv "$left" "$work/terraform.tfstate"
}

# Commit the state in the folder on the commit of main that it began with.
keep() {
  recover
  changed || return 0
  local base serial branch tree commit file
  for file in "$work/terraform.tfstate" "$work/terraform.tfstate.backup"; do
    encrypted "$file" || refuse "$file is not an encrypted state, so it is not committed; it stays there"
  done
  base=$(<"$home/base")
  serial=$(jq .serial "$work/terraform.tfstate")
  branch=terraform-state-$serial-${base:0:8}
  export GIT_INDEX_FILE=$home/index
  git read-tree "$base"
  git update-index --add \
    --cacheinfo "100644,$(git hash-object -w --no-filters "$work/terraform.tfstate"),$state" \
    --cacheinfo "100644,$(git hash-object -w --no-filters "$work/terraform.tfstate.backup"),$state.backup"
  tree=$(git write-tree)
  unset GIT_INDEX_FILE
  rm "$home/index"
  commit=$(git commit-tree -S -p "$base" "$tree" <<EOF
chore(terraform): record the state after an apply

OpenTofu ran with main's configuration and left the state with serial
$serial.

Change-Id: I$(printf '%s %s' "$tree" "$base" | git hash-object --stdin)
EOF
  ) || refuse "the commit of the new state was not signed; the state stays in $work, and the next run tries it again"
  git update-ref "refs/heads/$branch" "$commit"
  printf '%s %s\n' "$branch" "$commit" >"$home/unlanded.new"
  mv "$home/unlanded.new" "$home/unlanded"
  clear_work
}

clear_work() {
  rm -rf "$home/base" "$home/planned" "$work"
}

# The state of the last apply is on main when main has it or a later one.
landed() {
  local branch commit
  [ -e "$home/unlanded" ] || return 0
  read -r branch commit <"$home/unlanded"
  if [ "$(git rev-parse "$main:$state")" != "$(git rev-parse "$commit:$state")" ] \
    && ! jq -en --slurpfile now <(git cat-file blob "$main:$state") --slurpfile last <(git cat-file blob "$commit:$state") \
      '$now[0].lineage == $last[0].lineage and $now[0].serial > $last[0].serial' >/dev/null; then
    refuse "the state after the last apply is not on main yet, and with main's older state OpenTofu would create existing resources a second time." \
      "Bring this commit to main first: $commit, branch $branch"
  fi
  git update-ref -d "refs/heads/$branch" "$commit" 2>/dev/null || true
  rm "$home/unlanded"
}

# A folder with main's configuration and state, ready for OpenTofu.
prepare() {
  mkdir "$1"
  git cat-file blob "$main:$state" >"$1/terraform.tfstate"
  git cat-file blob "$main:$state.backup" >"$1/terraform.tfstate.backup"
  ln -s "$configuration" "$1/config.tf.json"
  cd "$1"
  tofu init -input=false -no-color >init.log 2>&1 || {
    cat init.log >&2
    exit 1
  }
}

keep
landed

case $action in
  plan)
    clear_work
    echo "Planning main ${main:0:12} with its state, serial $(git cat-file blob "$main:$state" | jq .serial)."
    prepare "$work"
    printf '%s\n' "$main" >"$home/base"
    # One at a time, so that a security key is asked for one touch at a time.
    tofu plan -input=false -parallelism=1 -out=tfplan "$@"
    printf '%s\n' "$main" >"$home/planned"
    echo "This is the plan of main ${main:0:12}. To carry it out: just terraform apply"
    ;;
  apply)
    [ -e "$home/planned" ] || refuse "there is no plan; run just terraform plan first"
    planned=$(<"$home/planned")
    [ "$planned" = "$main" ] || refuse "main moved from ${planned:0:12} to ${main:0:12} since the plan; run just terraform plan again"
    status=0
    # An interrupt goes to OpenTofu, which ends in order; its state is kept.
    trap : INT TERM HUP
    (cd "$work" && tofu apply -input=false "$@" tfplan) || status=$?
    recover
    if ! changed; then
      [ "$status" -ne 0 ] || clear_work
      echo "The apply changed nothing$([ "$status" -eq 0 ] || echo " and ended with an error; the plan is still there")."
      exit "$status"
    fi
    keep
    read -r branch commit <"$home/unlanded"
    [ "$status" -eq 0 ] || echo "The apply ended with an error, and part of it was done."
    echo "The state is commit $commit, branch $branch. No further plan or apply runs until that commit is on main."
    [ "$status" -ne 0 ] || echo "Applied."
    exit "$status"
    ;;
  state)
    look=$(mktemp -d "$home/look.XXXXXX")
    trap 'rm -rf "$look"' EXIT
    prepare "$look/work"
    tofu state list
    ;;
  *) refuse "$action is none of plan, apply and state" ;;
esac
