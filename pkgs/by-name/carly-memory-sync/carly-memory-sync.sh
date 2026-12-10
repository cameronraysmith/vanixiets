# carly-memory-sync REPOSITORY HOST commits REPOSITORY's carly/ and to-do
# queue to the checked-out branch, unsigned, as the account's own git
# identity, with every git transport refused. gitleaks scans what the commit
# adds; a finding commits nothing, writes .git/carly-sync.stopped and exits
# 1, as does every later run until a person deletes that marker. The clone's
# hooks do not run on these commits: unattended, a hook may rewrite files,
# need a dev shell or prompt, and the job scans what it commits itself.

if [[ $# -ne 2 ]]; then
  echo "usage: carly-memory-sync REPOSITORY HOST" >&2
  exit 2
fi
repository=$1
host=$2
pathspecs=(carly logs/todo)

export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=protocol.allow
export GIT_CONFIG_VALUE_0=never
export GIT_TERMINAL_PROMPT=0

log() {
  printf '%s carly-memory-sync %s %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$host" "$*"
}

if [[ ! -e $repository/.git ]]; then
  log "no clone at $repository"
  exit 0
fi

cd "$repository"
gitdir=$(git rev-parse --absolute-git-dir)
stopMarker=$gitdir/carly-sync.stopped

exec 9>"$gitdir/carly-sync.lock"
if ! flock --nonblock 9; then
  log "another run holds the lock"
  exit 0
fi

if [[ -e $stopMarker ]]; then
  log "stopped: $stopMarker exists; resolve what it names, then delete it"
  exit 1
fi

for busy in rebase-merge rebase-apply MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD index.lock; do
  if [[ -e $gitdir/$busy ]]; then
    log "busy: $busy"
    exit 0
  fi
done

present=()
for spec in "${pathspecs[@]}"; do
  if [[ -e $spec ]] || [[ -n $(git ls-tree HEAD -- "$spec") ]]; then
    present+=("$spec")
  fi
done
if [[ ${#present[@]} -eq 0 ]]; then
  log "clean"
  exit 0
fi

# gitleaks scans what the commit adds, staged against HEAD in a private
# index, and the commit is made from that same index, so nothing written
# meanwhile enters it unscanned and the person's staged changes stay as
# they are.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_INDEX_FILE=$work/index
git read-tree HEAD
git add --all -- "${present[@]}"

mapfile -t changed < <(git diff --cached --name-only --no-renames HEAD)
if [[ ${#changed[@]} -eq 0 ]]; then
  log "clean"
  exit 0
fi

if ! gitleaks git --staged --redact --no-banner --log-level error \
  --report-format json --report-path "$work/findings.json" . >/dev/null; then
  if [[ -s $work/findings.json ]] && findings=$(jq -r '.[] | "\(.RuleID) \(.File)"' "$work/findings.json") && [[ -n $findings ]]; then
    {
      echo "gitleaks found these rule matches in what carly-memory-sync was about to commit; nothing was committed."
      echo "Remove the secret from each file, treat it as exposed, then delete this file to resume."
      echo "$findings"
    } >"$stopMarker"
    log "stopped: gitleaks found ${findings//$'\n'/, }; nothing committed; see $stopMarker"
  else
    log "gitleaks failed without a report; nothing committed"
  fi
  exit 1
fi

git commit --quiet --no-gpg-sign --no-verify \
  --message "carly-sync($host): ${#changed[@]} files"
commit=$(git rev-parse --short HEAD)

# The real index follows the new commit for the committed paths only.
unset GIT_INDEX_FILE
git reset --quiet -- "${present[@]}"
log "committed $commit ${#changed[@]} files"
