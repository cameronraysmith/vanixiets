# Which pull requests gh-queue-open-prs queues.
# usage: test.sh <gh-queue-open-prs.sh>
set -euo pipefail
script=$1
dir=$(mktemp -d)
export FORGE="$dir" PATH="$dir/bin:$PATH"
mkdir "$dir/bin"

# Answers from files, and writes down what would change something at GitHub.
cat >"$dir/bin/gh" <<GH
#!$(command -v bash)
GH
cat >>"$dir/bin/gh" <<'GH'
set -euo pipefail
filter=.
all=("$@")
for ((i = 0; i < $#; i++)); do
  if [[ "${all[i]}" == --jq ]]; then filter=${all[i + 1]}; fi
done
case "$1 $2" in
  "api -X" | "pr merge") echo "${GH_REPO:-}: $*" >>"$FORGE/changes" ;;
  "api repos/o/r") cat "$FORGE/repo.json" ;;
  "api repos/o/r/rulesets")
    if [[ -e "$FORGE/no-rules" ]]; then
      echo "gh: Upgrade to GitHub Pro (HTTP 403)" >&2
      exit 1
    fi
    jq -r "$filter" <<<'[{"id":7,"target":"branch","enforcement":"active"}]'
    ;;
  "api repos/o/r/rulesets/7")
    echo '{"conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"]}},"rules":[{"type":"required_status_checks","parameters":{"required_status_checks":[{"context":"build"},{"context":"gitea-mq"}]}}]}'
    ;;
  "api repos/o/r/branches/main/protection") exit 1 ;;
  "pr list") cat "$FORGE/prs.json" ;;
  *)
    echo "gh stand-in: $*" >&2
    exit 99
    ;;
esac
GH
chmod +x "$dir/bin/gh"

pr() { # <number> <conclusion of build> [<label>]
  jq -n --argjson n "$1" --arg c "$2" --arg l "${3:-}" '{
    number: $n, title: "change \($n)", isDraft: false, baseRefName: "main",
    mergeable: "MERGEABLE", autoMergeRequest: null, headRefOid: "c0ffee\($n)",
    labels: (if $l == "" then [] else [{name: $l}] end),
    statusCheckRollup: [{__typename: "CheckRun", name: "build",
      status: (if $c == "" then "IN_PROGRESS" else "COMPLETED" end), conclusion: $c}]}'
}
{
  pr 11 SUCCESS
  pr 12 SUCCESS
  pr 13 FAILURE
  pr 14 ""
  pr 15 SUCCESS merge-queue
} | jq -s . >"$dir/prs.json"

auto_merge() {
  echo "{\"default_branch\":\"main\",\"allow_auto_merge\":$1,\"allow_rebase_merge\":true}" >"$dir/repo.json"
}
failures=0
# expect <case> <exit code> <text in the output> <changes, one a line> <argument>...
expect() {
  local name=$1 code=$2 text=$3 changes=$4 got=0
  shift 4
  : >"$dir/changes"
  bash "$script" -R o/r "$@" >"$dir/out" 2>&1 || got=$?
  if [[ $got != "$code" || $(<"$dir/changes") != "$changes" ]] || ! grep -qF -- "$text" "$dir/out"; then
    echo "FAILED: $name (exit $got)"
    cat "$dir/out" "$dir/changes"
    failures=$((failures + 1))
  fi
}
merge() { echo "o/r: pr merge $1 --auto --rebase --match-head-commit c0ffee$1"; }

auto_merge true
expect "every green one" 0 "Authorized: 2" "$(merge 11 && merge 12)"
expect "all but one" 0 "Authorized: 1" "$(merge 12)" 11
expect "a named one" 0 "Authorized: 1" "$(merge 12)" --only 12
expect "a named one at the commit that was read" 0 "Authorized: 1" "$(merge 12)" --only 12@c0ffee12
expect "one that has moved since stops all" 1 "Refused: #12 is at c0ffee12 now, not at 0123456." "" --only 11 12@0123456
expect "one named twice" 0 "Authorized: 1" "$(merge 12)" --only 12 12
expect "a named one, reading only" 0 "on 1 PR(s)." "" -n --only 12
expect "the command to copy" 0 "gh-queue-open-prs -R o/r --only 11@c0ffee11 12@c0ffee12" "" -n
expect "a failing one stops all" 1 "Refused: #13 is failing." "" --only 12 13
expect "a running one stops all" 1 "Refused: #14 is pending." "" --only 14 12
expect "a running one with --pending" 0 "Authorized: 1" "$(merge 14)" --only 14 --pending
expect "one that is not open" 1 "Refused: #99 is no open PR of o/r." "" --only 12 99
expect "one that is queued already" 0 "#15 is queued already." "$(merge 12)" --only 15 12
expect "no number" 1 "at least one PR" "" --only
expect "a number away from --only" 1 "names a PR to leave out" "" --only 12 -n 11

auto_merge false
expect "a repository that does not allow auto-merge" 1 "does not allow auto-merge" "" --only 12

touch "$dir/no-rules"
expect "a repository without rules" 1 "just commits propose" ""
expect "a repository without rules, with --require" 1 "just commits propose" "" --require build

[[ $failures == 0 ]]
