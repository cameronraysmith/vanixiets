# Integration test of pull-request-notes: a scratch repository and its bare
# remote, and the fake GraphQL API of ./fake_github.py, which reads
# pulls.json for each commit's associated pull requests.
set -euo pipefail

fail() {
  echo "pull-request-notes test: $*" >&2
  exit 1
}

cd "$TMPDIR"
export HOME="$TMPDIR/home" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=author GIT_AUTHOR_EMAIL=author@example.com
export GIT_COMMITTER_NAME=notes GIT_COMMITTER_EMAIL=notes@example.com
export GITHUB_TOKEN=test-token
mkdir -p "$HOME" state

git init -q --bare -b main remote.git
git clone -q remote.git work 2>/dev/null
commit() {
  git -C work commit -q --allow-empty -m "$1"
  git -C work rev-parse HEAD
}
direct=$(commit "direct push")
one=$(commit "one")
two_a=$(commit "two a")
two_b=$(commit "two b")
both=$(commit "both")
git -C work push -q origin main

url() { echo "https://github.com/acme/widget/pull/$1"; }
pull() { jq -nc --argjson n "$1" --arg s "${2:-MERGED}" --arg b "${3:-main}" \
  '{number: $n, url: "https://github.com/acme/widget/pull/\($n)", state: $s, baseRefName: $b}'; }
pulls=$(jq -n \
  --arg one "$one" --argjson p1 "$(pull 1)" \
  --arg a "$two_a" --arg b "$two_b" --argjson p2 "$(pull 2)" \
  --arg both "$both" --argjson p3 "$(pull 3)" --argjson p4 "$(pull 4)" \
  --argjson closed "$(pull 5 CLOSED)" --argjson other "$(pull 6 MERGED other)" \
  '{($one): [$p1], ($a): [$p2], ($b): [$p2], ($both): [$p4, $closed, $p3, $other]}')
printf '%s\n' "$pulls" >state/pulls.json
add_pull() {
  jq --arg c "$1" --argjson p "$(pull "$2")" '.[$c] += [$p]' state/pulls.json >state/pulls.new
  mv state/pulls.new state/pulls.json
}

python3 "$FAKE_GITHUB" port state &
api_pid=$!
trap 'kill "$api_pid" 2>/dev/null || true' EXIT
while [ ! -s port ]; do sleep 0.1; done
api="http://127.0.0.1:$(cat port)/graphql"

# run <label> <args...>: pull-request-notes in work, its output in <label>.out
# and its status in $status; the API's request log starts empty.
run() {
  local label=$1
  shift
  : >state/requests
  status=0
  (cd work && pull-request-notes --repository acme/widget --graphql-url "$api" "$@") \
    >"$label.out" 2>&1 || status=$?
  sed "s/^/$label> /" "$label.out"
}
note() { git -C "${2:-remote.git}" notes --ref=pull-requests show "$1" 2>/dev/null; }
notes_tip() { git -C remote.git rev-parse -q --verify refs/notes/pull-requests || true; }
expect_note() {
  local commit=$1 label=$2
  shift 2
  [ "$(note "$commit")" = "$(printf '%s\n' "$@")" ] ||
    fail "$label: note of $commit is '$(note "$commit")', expected '$*'"
}

# dry run: prints the notes it would add, names the commit without a pull
# request, and creates no notes ref, local or remote.
run dry --dry-run --rev main
[ "$status" = 0 ] || fail "dry run: exited $status"
grep -qxF "no pull request: $direct" dry.out || fail "dry run: the direct push is not named"
grep -qxF "    Pull-Request: $(url 3)" dry.out || fail "dry run: the planned notes are not printed"
[ -z "$(notes_tip)" ] || fail "dry run: the remote has a notes ref"
git -C work rev-parse -q --verify refs/notes/pull-requests >/dev/null && fail "dry run: a local notes ref exists"

# first run: one notes commit; a commit of two pull requests gets two lines, a
# closed one and one merged into another base count for nothing, a direct
# push gets no note.
run first --rev main
[ "$status" = 0 ] || fail "first run: exited $status"
expect_note "$one" "first run" "Pull-Request: $(url 1)"
expect_note "$two_a" "first run" "Pull-Request: $(url 2)"
expect_note "$two_b" "first run" "Pull-Request: $(url 2)"
expect_note "$both" "first run" "Pull-Request: $(url 3)" "Pull-Request: $(url 4)"
[ -z "$(note "$direct")" ] || fail "first run: the direct push has a note"
[ "$(git -C remote.git rev-list --count refs/notes/pull-requests)" = 1 ] ||
  fail "first run: expected one notes commit"
grep -q "5 commits examined, 4 with a pull request, 1 without, 4 notes added" first.out ||
  fail "first run: wrong summary"

# rerun: the default range examines and asks nothing; over the whole branch
# it asks about every commit and pushes nothing.
tip=$(notes_tip)
run rerun --rev main
[ "$status" = 0 ] || fail "rerun: exited $status"
grep -q "examining 0 commits" rerun.out || fail "rerun: examined commits already noted"
[ ! -s state/requests ] || fail "rerun: asked the API about nothing to examine"
run whole main
[ "$status" = 0 ] || fail "rerun over the branch: exited $status"
[ "$(cat state/requests)" = 5 ] || fail "rerun over the branch: did not ask about every commit"
[ "$(notes_tip)" = "$tip" ] || fail "rerun over the branch: the notes ref moved"

# append: a pull request newly associated with a noted commit is appended to
# its note, which keeps its line.
add_pull "$one" 7
run append main
[ "$status" = 0 ] || fail "append: exited $status"
expect_note "$one" append "Pull-Request: $(url 1)" "Pull-Request: $(url 7)"
expect_note "$both" append "Pull-Request: $(url 3)" "Pull-Request: $(url 4)"
[ "$(git -C remote.git rev-list --count refs/notes/pull-requests)" = 2 ] ||
  fail "append: expected one more notes commit"

# new push: the default range examines exactly the pushed commit.
pushed=$(commit "pushed")
git -C work push -q origin main
add_pull "$pushed" 8
run push --rev main
[ "$status" = 0 ] || fail "new push: exited $status"
grep -q "examining 1 commits" push.out || fail "new push: examined more than the pushed commit"
expect_note "$pushed" "new push" "Pull-Request: $(url 8)"

# another writer: notes pushed during the lookup reject the run's push; it
# merges them, keeping both writers' lines on one commit, and pushes again.
raced=$(commit "raced")
git -C work push -q origin main
add_pull "$raced" 9
git clone -q remote.git other 2>/dev/null
cat >state/on-query <<EOF
#!/bin/sh
set -e
cd "$TMPDIR/other"
git fetch -q origin "+refs/notes/pull-requests:refs/notes/pull-requests"
git notes --ref=pull-requests add -m "Pull-Request: $(url 10)" "$raced"
git push -q origin refs/notes/pull-requests
EOF
chmod +x state/on-query
run race --rev main
[ "$status" = 0 ] || fail "another writer: exited $status"
[ -e state/on-query.ran ] || fail "another writer: the other writer did not run"
grep -q "push rejected" race.out || fail "another writer: the push was not rejected"
expect_note "$raced" "another writer" "Pull-Request: $(url 10)" "Pull-Request: $(url 9)"
expect_note "$pushed" "another writer" "Pull-Request: $(url 8)"
expect_note "$one" "another writer" "Pull-Request: $(url 1)" "Pull-Request: $(url 7)"

# staged: --no-push writes the note to the local ref only; the next run, with
# nothing left to look up, pushes it.
staged=$(commit "staged")
git -C work push -q origin main
add_pull "$staged" 12
tip=$(notes_tip)
run staged --rev main --no-push
[ "$status" = 0 ] || fail "staged: exited $status"
[ "$(notes_tip)" = "$tip" ] || fail "staged: the remote notes ref moved"
[ "$(note "$staged" work)" = "Pull-Request: $(url 12)" ] || fail "staged: no local note"
run publish --rev main
[ "$status" = 0 ] || fail "publish: exited $status"
grep -q "examining 0 commits" publish.out || fail "publish: examined commits already noted"
expect_note "$staged" publish "Pull-Request: $(url 12)"

# API failure: the run fails, writes no note and pushes nothing.
tip=$(notes_tip)
local_tip=$(git -C work rev-parse refs/notes/pull-requests)
broken=$(commit "broken")
git -C work push -q origin main
add_pull "$broken" 11
touch state/fail
run api --rev main
rm state/fail
[ "$status" != 0 ] || fail "API failure: the run succeeded"
grep -q "nothing written" api.out || fail "API failure: the message does not say nothing was written"
[ "$(notes_tip)" = "$tip" ] || fail "API failure: the remote notes ref moved"
[ "$(git -C work rev-parse refs/notes/pull-requests)" = "$local_tip" ] ||
  fail "API failure: the local notes ref moved"

# rejected twice: a remote refusing the notes ref fails the run, saying so.
cat >remote.git/hooks/pre-receive <<'EOF'
#!/bin/sh
while read -r old new ref; do
  [ "$ref" != refs/notes/pull-requests ] || { echo "notes are read-only" >&2; exit 1; }
done
EOF
chmod +x remote.git/hooks/pre-receive
run rejected --rev main
[ "$status" = 1 ] || fail "rejected twice: exited $status, expected 1"
grep -q "rejected again" rejected.out || fail "rejected twice: the message does not say so"
[ "$(notes_tip)" = "$tip" ] || fail "rejected twice: the remote notes ref moved"
[ "$(note "$broken" work)" = "Pull-Request: $(url 11)" ] ||
  fail "rejected twice: the note is not kept in the local ref"
