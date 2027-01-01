#!/usr/bin/env bash
# Report every open PR against the queue's required-check set and authorize
# gitea-mq by enabling GitHub native auto-merge on the ones that are green.
#
# The required set is derived from the live forge configuration (active branch
# rulesets that cover the target branch, unioned with classic protection), the
# same source gitea-mq uses (internal/monitor/monitor.go::ResolveRequiredChecks,
# internal/github/forge.go::GetRequiredChecks). The queue's own context is
# excluded: it is posted only after enqueue, so requiring it would deadlock.
set -euo pipefail

show_help() {
  cat <<'HELP'
Report required-check status for open PRs and authorize the merge queue

Usage: gh-queue-open-prs [OPTIONS] [EXCLUDE...]
       gh-queue-open-prs [OPTIONS] --only PR...

Reads the required status checks from the repository's live branch rulesets
and classic protection, evaluates every open PR against that set, prints one
verdict line per PR, then enables GitHub native auto-merge on each green,
eligible PR. Enabling auto-merge is the enqueue signal: gitea-mq picks the PR
up, tests it in a batch, and lands it asynchronously.

Arguments:
  EXCLUDE...               PR numbers to leave untouched

Options:
  -n, --dry-run            Report only; change nothing
      --only PR...         Queue these PRs and no other. If one of them is not
                           open or not green, none is queued. 12@<commit>
                           queues #12 only while that commit is its head
  -R, --repo OWNER/NAME    The repository (default: the one you are in)
  -l, --limit N            Authorize at most N PRs this run (0 = no cap)
  -m, --merge-method M     rebase | merge | squash (default: rebase)
  -b, --base BRANCH        Target branch (default: repository default branch)
      --require CONTEXT    Override the derived required set (repeatable)
      --queue-check NAME   Queue-owned context to exclude (default: gitea-mq)
      --pending            Also authorize PRs whose required checks are still
                           running; auto-merge waits for them
      --approve            Submit an approving review alongside authorization
      --fetch-limit N      Max open PRs to fetch (default: 200)
  -h, --help               Show this help message

Verdicts:
  green         every required check passed; eligible for authorization
  pending       at least one required check queued, running, or not yet posted
  failing       at least one required check failed
  queued        auto-merge or the label merge-queue is on already; left alone
  stacked       targets a branch other than BASE; stack members
                are authorized by labelling the topmost PR only
  conflicting   not mergeable against BASE; rebase it first
  draft         draft PR

Examples:
  gh-queue-open-prs -n                 # report only
  gh-queue-open-prs                    # authorize every green PR
  gh-queue-open-prs --only 12 15       # queue #12 and #15, both green
  gh-queue-open-prs --only 12@1a2b3c4d # queue #12 if its head is still 1a2b3c4d
  gh-queue-open-prs -R sciexp/vanixiets -n    # from any folder
  gh-queue-open-prs -l 20              # authorize at most one batch worth
  gh-queue-open-prs 2956               # authorize all green PRs except #2956
  gh-queue-open-prs --approve -l 5     # approve and authorize five

Requirements:
  - GitHub CLI (gh) authenticated with repo scope
  - Run inside a git repository with a GitHub remote, or name one with -R
HELP
}

dry_run=false
approve=false
allow_pending=false
limit=0
fetch_limit=200
merge_method="rebase"
base=""
queue_check="gitea-mq"
queue_label="merge-queue"
repo=""
exclude_prs=()
only=false
only_prs=()
declare -A read_heads=()
require_override=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    -h | --help)
      show_help
      exit 0
      ;;
    -n | --dry-run)
      dry_run=true
      shift
      ;;
    --only)
      only=true
      shift
      while [[ "${1:-}" =~ ^([0-9]+)(@([0-9a-f]{7,40}))?$ ]]; do
        only_prs+=("${BASH_REMATCH[1]}")
        if [[ -n "${BASH_REMATCH[3]}" ]]; then read_heads[${BASH_REMATCH[1]}]=${BASH_REMATCH[3]}; fi
        shift
      done
      ;;
    -R | --repo)
      repo="$2"
      shift 2
      ;;
    -l | --limit)
      limit="$2"
      shift 2
      ;;
    -m | --merge-method)
      merge_method="$2"
      shift 2
      ;;
    -b | --base)
      base="$2"
      shift 2
      ;;
    --require)
      require_override+=("$2")
      shift 2
      ;;
    --queue-check)
      queue_check="$2"
      shift 2
      ;;
    --pending)
      allow_pending=true
      shift
      ;;
    --approve)
      approve=true
      shift
      ;;
    --fetch-limit)
      fetch_limit="$2"
      shift 2
      ;;
    -*)
      echo "Error: Unknown option: $1" >&2
      echo "Try 'gh-queue-open-prs --help' for more information." >&2
      exit 1
      ;;
    *)
      if ! [[ "$1" =~ ^[0-9]+$ ]]; then
        echo "Error: PR number must be a positive integer: $1" >&2
        exit 1
      fi
      exclude_prs+=("$1")
      shift
      ;;
  esac
done

case "$merge_method" in
  rebase | merge | squash) ;;
  *)
    echo "Error: --merge-method must be rebase, merge, or squash: $merge_method" >&2
    exit 1
    ;;
esac

for n in "$limit" "$fetch_limit"; do
  [[ "$n" =~ ^[0-9]+$ ]] || {
    echo "Error: numeric option value expected: $n" >&2
    exit 1
  }
done

if $only && [[ ${#only_prs[@]} -eq 0 ]]; then
  echo "Error: --only needs the number of at least one PR." >&2
  exit 1
fi
if $only && [[ ${#exclude_prs[@]} -gt 0 ]]; then
  echo "Error: ${exclude_prs[*]}: a PR number that does not directly follow --only excludes that PR. Put every PR to queue directly after --only." >&2
  exit 1
fi

[[ -n "$repo" ]] || repo=$(gh repo view --json nameWithOwner --jq '.nameWithOwner')
export GH_REPO="$repo"
repo_json=$(gh api "repos/$repo")
default_branch=$(jq -r '.default_branch' <<<"$repo_json")
[[ -n "$base" ]] || base="$default_branch"

# Asked for even with --require, and before auto-merge: a repository without
# rules cannot be helped by allowing auto-merge there.
if ! ruleset_ids=$(gh api "repos/$repo/rulesets" \
  --jq '.[] | select(.target == "branch" and .enforcement == "active") | .id'); then
  echo "Error: could not read the branch rulesets of $repo from GitHub, so its required checks are unknown." >&2
  echo "In sciexp/orbifold 'just commits propose <commit> <branch> <title>' verifies a commit, opens its PR and queues it; run it again without --hold for a PR that was held." >&2
  exit 1
fi

if [[ "$(jq -r '.allow_auto_merge' <<<"$repo_json")" != "true" ]]; then
  echo "Error: $repo does not allow auto-merge; enable it in repository settings." >&2
  exit 1
fi

method_allowed=$(jq -r --arg m "$merge_method" '
  {rebase: .allow_rebase_merge, merge: .allow_merge_commit, squash: .allow_squash_merge}[$m]
' <<<"$repo_json")
if [[ "$method_allowed" != "true" ]]; then
  echo "Error: $repo does not allow the $merge_method merge method." >&2
  exit 1
fi

# Required-check set: active branch rulesets covering BASE, plus classic
# protection, minus the queue-owned context.
if [[ ${#require_override[@]} -gt 0 ]]; then
  mapfile -t required < <(printf '%s\n' "${require_override[@]}" | sort -u)
  required_source="--require"
else
  contexts=$(
    for id in $ruleset_ids; do
      gh api "repos/$repo/rulesets/$id" \
        | jq -r --arg base "$base" --arg default "$default_branch" '
          (((.conditions.ref_name.include) // []) | any(
              . == "~ALL"
              or (. == "~DEFAULT_BRANCH" and $base == $default)
              or . == ("refs/heads/" + $base)
            )) as $covers
          | select($covers)
          | .rules[]?
          | select(.type == "required_status_checks")
          | .parameters.required_status_checks[]?.context
        '
    done
    if classic=$(gh api "repos/$repo/branches/$base/protection" \
      --jq '.required_status_checks.contexts[]?' 2>/dev/null); then
      printf '%s\n' "$classic"
    fi
  )
  mapfile -t required < <(printf '%s\n' "$contexts" | sed '/^$/d' | sort -u | grep -vxF "$queue_check" || true)
  required_source="forge configuration"
fi

if [[ ${#required[@]} -eq 0 ]]; then
  echo "Error: no required checks derived from $required_source for $base." >&2
  echo "The landing gate would be empty; pass --require explicitly if intended." >&2
  exit 1
fi

echo "Repository:      $repo"
echo "Target branch:   $base"
echo "Queue context:   $queue_check (excluded; posted after enqueue)"
echo "Required checks: ${required[*]}  [$required_source]"
echo "Merge method:    $merge_method --auto"
echo

prs_json=$(gh pr list --state open --base "$base" --limit "$fetch_limit" \
  --json number,title,isDraft,baseRefName,mergeable,autoMergeRequest,headRefOid,labels,statusCheckRollup)
# gh --base filters server-side; stack members targeting other branches are
# fetched separately so they are reported rather than silently dropped.
stacked_json=$(gh pr list --state open --limit "$fetch_limit" \
  --json number,title,baseRefName \
  | jq --arg base "$base" '[.[] | select(.baseRefName != $base)]')

report=$(jq -r \
  --argjson required "$(printf '%s\n' "${required[@]}" | jq -R . | jq -s .)" \
  --argjson exclude "$(printf '%s\n' "${exclude_prs[@]+"${exclude_prs[@]}"}" | jq -R 'select(length > 0) | tonumber' | jq -s .)" \
  --arg label "$queue_label" '
  def passing: ["SUCCESS", "NEUTRAL", "SKIPPED"];
  def failing: ["FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE"];

  .[]
  | . as $pr
  | ([$required[]
      | . as $ctx
      | ([$pr.statusCheckRollup[]? | select((.name // .context) == $ctx)] | last) as $e
      | if $e == null then
          { ctx: $ctx, state: "missing", kind: "pending" }
        elif ($e.__typename == "CheckRun" and $e.status != "COMPLETED") then
          { ctx: $ctx, state: ($e.status | ascii_downcase), kind: "pending" }
        else
          (($e.conclusion // $e.state // "") | ascii_upcase) as $st
          | { ctx: $ctx,
              state: $st,
              kind: (if passing | index($st) then "pass"
                     elif failing | index($st) then "fail"
                     else "pending" end) }
        end
     ]) as $checks
  | (if any($checks[]; .kind == "fail") then "failing"
     elif any($checks[]; .kind == "pending") then "pending"
     else "green" end) as $checkVerdict
  | (if $pr.isDraft then "draft"
     elif ($exclude | index($pr.number)) then "excluded"
     elif $pr.autoMergeRequest != null then "queued"
     elif ([$pr.labels[].name] | index($label)) then "queued"
     elif $pr.mergeable == "CONFLICTING" then "conflicting"
     else $checkVerdict end) as $verdict
  | [ ($pr.number | tostring),
      $verdict,
      ([$checks[] | select(.kind != "pass") | .ctx + "=" + .state] | join(",") | if . == "" then "-" else . end),
      $pr.title
    ] | @tsv
' <<<"$prs_json")

stacked_report=$(jq -r '.[] | [(.number | tostring), "stacked", "base=" + .baseRefName, .title] | @tsv' <<<"$stacked_json")

if [[ -n "$stacked_report" ]]; then
  report=$(printf '%s\n%s' "$report" "$stacked_report")
fi

printf '%-7s %-12s %-14s %s\n' "PR" "VERDICT" "BLOCKERS" "TITLE"
while IFS=$'\t' read -r num verdict blockers title; do
  [[ -n "$num" ]] || continue
  printf '%-7s %-12s %-14s %s\n' "#$num" "$verdict" "$blockers" "$title"
done <<<"$report"
echo

green=()
pending=()
while IFS=$'\t' read -r num verdict _ _; do
  [[ -n "$num" ]] || continue
  case "$verdict" in
    green) green+=("$num") ;;
    pending) pending+=("$num") ;;
  esac
done <<<"$report"

candidates=("${green[@]+"${green[@]}"}")
if $allow_pending; then
  candidates+=("${pending[@]+"${pending[@]}"}")
fi

head_of() { jq -r --argjson pr "$1" '.[] | select(.number == $pr) | .headRefOid' <<<"$prs_json"; }

if $only; then
  named=()
  refused=false
  for pr in "${only_prs[@]}"; do
    verdict=$(awk -F '\t' -v pr="$pr" '$1 == pr { print $2; exit }' <<<"$report")
    head=$(head_of "$pr")
    if [[ -n "$head" && "$head" != "${read_heads[$pr]-}"* ]]; then
      echo "Refused: #$pr is at ${head:0:12} now, not at ${read_heads[$pr]}." >&2
      refused=true
    elif [[ " ${named[*]-} " == *" $pr "* ]]; then
      continue
    elif [[ " ${candidates[*]-} " == *" $pr "* ]]; then
      named+=("$pr")
    elif [[ "$verdict" == "queued" ]]; then
      echo "#$pr is queued already."
    else
      echo "Refused: #$pr is ${verdict:-no open PR of $repo}." >&2
      refused=true
    fi
  done
  if $refused; then
    echo "Nothing was queued. Name only PRs that are green above." >&2
    exit 1
  fi
  candidates=("${named[@]+"${named[@]}"}")
fi

if [[ ${#candidates[@]} -eq 0 ]]; then
  echo "Nothing to authorize."
  exit 0
fi

if [[ "$limit" -gt 0 && ${#candidates[@]} -gt "$limit" ]]; then
  candidates=("${candidates[@]:0:$limit}")
  echo "Limiting authorization to $limit PR(s)."
fi

echo "Authorizing: ${candidates[*]}"
if $dry_run; then
  echo "[Dry run] Would enable auto-merge (--auto --$merge_method) on ${#candidates[@]} PR(s)."
  if $approve; then echo "[Dry run] Would also approve those PRs."; fi
  as_seen=()
  for pr in "${candidates[@]}"; do
    head=$(head_of "$pr")
    as_seen+=("$pr@${head:0:12}")
  done
  echo "To queue them only at these commits: gh-queue-open-prs -R $repo --only ${as_seen[*]}"
  exit 0
fi

authorized=0
failed=0
for pr in "${candidates[@]}"; do
  if $approve; then
    gh pr review "$pr" --approve || echo "Warning: failed to approve PR #$pr" >&2
  fi
  echo "Enqueueing PR #$pr..."
  # GitHub refuses when a push came after the look above. After one that comes
  # later still, the queue lets the PR go and switches auto-merge off.
  if gh pr merge "$pr" --auto "--$merge_method" --match-head-commit "$(head_of "$pr")"; then
    authorized=$((authorized + 1))
  else
    echo "Warning: failed to enable auto-merge on PR #$pr" >&2
    failed=$((failed + 1))
  fi
done

echo
echo "Authorized: $authorized, Failed: $failed"
echo "Landing now belongs to the queue; watch the $queue_check status on each PR."
