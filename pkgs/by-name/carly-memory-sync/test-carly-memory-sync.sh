# Runs carly-memory-sync against scratch clones of a local bare repository
# under a home whose git config signs every commit with a key that does not
# exist, so a signed commit would fail.

root=$(mktemp -d)
export HOME=$root/home
mkdir -p "$HOME"
git config --global user.name "Test Person"
git config --global user.email "test.person@example.invalid"
git config --global init.defaultBranch main
git config --global commit.gpgsign true
git config --global gpg.format ssh
git config --global user.signingkey "$root/absent-signing-key"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

origin=$root/origin.git
git init --quiet --bare "$origin"
seed=$root/seed
git init --quiet "$seed"
mkdir -p "$seed/carly/hosts/testhost/memory"
echo "memory" >"$seed/carly/MEMORY.md"
echo "user" >"$seed/carly/USER.md"
echo "note" >"$seed/carly/hosts/testhost/memory/2026-01-01.md"
echo "readme" >"$seed/README.md"
printf 'carly/memory\ncarly/schedule.json\n' >"$seed/.gitignore"
git -C "$seed" add --all
git -C "$seed" -c commit.gpgsign=false commit --quiet --message seed
git -C "$seed" push --quiet "$origin" main

clone=$root/clone
git clone --quiet "$origin" "$clone"
ln -s hosts/testhost/memory "$clone/carly/memory"
originHead=$(git -C "$origin" rev-parse main)

tip() { git -C "$clone" rev-parse HEAD; }
run() { carly-memory-sync "$clone" testhost; }
noRemoteContact() {
  [[ $(git -C "$origin" rev-parse main) == "$originHead" ]] || fail "$1: the origin moved"
  [[ $(git -C "$clone" rev-parse origin/main) == "$originHead" ]] || fail "$1: origin/main moved"
}

# A missing clone is not an error.
out=$(carly-memory-sync "$root/absent" testhost) || fail "absent clone: non-zero exit"
[[ $out == *"no clone"* ]] || fail "absent clone: logged '$out'"

# Nothing changed: no commit.
before=$(tip)
run >/dev/null || fail "clean tree: non-zero exit"
[[ $(tip) == "$before" ]] || fail "clean tree: committed"

# Changes under carly/ are committed; the changes and staged work elsewhere
# are left as they were.
echo "more memory" >>"$clone/carly/MEMORY.md"
rm "$clone/carly/USER.md"
echo "today" >"$clone/carly/memory/2026-01-02.md"
echo "per host" >"$clone/carly/schedule.json"
echo "edited" >>"$clone/README.md"
echo "staged by hand" >"$clone/other.md"
git -C "$clone" add other.md
before=$(tip)
run >/dev/null || fail "change: non-zero exit"
[[ $(tip) != "$before" ]] || fail "change: nothing committed"
[[ $(git -C "$clone" log -1 --format=%s) == "carly-sync(testhost): 3 files" ]] ||
  fail "change: subject '$(git -C "$clone" log -1 --format=%s)'"
[[ $(git -C "$clone" log -1 --format='%an <%ae>|%cn <%ce>') == "Test Person <test.person@example.invalid>|Test Person <test.person@example.invalid>" ]] ||
  fail "change: identity '$(git -C "$clone" log -1 --format='%an <%ae>|%cn <%ce>')'"
! git -C "$clone" cat-file commit HEAD | grep -q '^gpgsig' || fail "change: commit is signed"
committed=$(git -C "$clone" diff-tree --no-commit-id --name-only -r HEAD | sort | tr '\n' ' ')
[[ $committed == "carly/MEMORY.md carly/USER.md carly/hosts/testhost/memory/2026-01-02.md " ]] ||
  fail "change: committed '$committed'"
[[ $(git -C "$clone" status --porcelain) == $' M README.md\nA  other.md' ]] ||
  fail "change: status after commit '$(git -C "$clone" status --porcelain)'"
noRemoteContact change

# A queue file outside carly/ is not committed, even in the same run as
# a change under carly/.
mkdir -p "$clone/logs/todo"
echo "queue" >"$clone/logs/todo/queue.md"
echo "with the queue" >>"$clone/carly/MEMORY.md"
run >/dev/null || fail "todo: non-zero exit"
[[ $(git -C "$clone" diff-tree --no-commit-id --name-only -r HEAD) == "carly/MEMORY.md" ]] ||
  fail "todo: committed '$(git -C "$clone" diff-tree --no-commit-id --name-only -r HEAD)'"
[[ $(git -C "$clone" status --porcelain -- logs) == "?? logs/" ]] ||
  fail "todo: status of logs '$(git -C "$clone" status --porcelain -- logs)'"

# A gitleaks finding commits nothing, not even the clean file beside it,
# writes the stop marker without the secret, and holds every later run.
prefix=ghp
body=Zx9Qw3Er7Ty1Ui5Op2As8Df4Gh6Jk0LmN3bV
secret="${prefix}_${body}"
echo "token $secret" >"$clone/carly/memory/2026-01-03.md"
echo "harmless" >>"$clone/carly/MEMORY.md"
before=$(tip)
indexBefore=$(git -C "$clone" ls-files --stage | sha256sum)
if out=$(run); then fail "finding: exit 0"; fi
[[ $(tip) == "$before" ]] || fail "finding: committed"
[[ $(git -C "$clone" ls-files --stage | sha256sum) == "$indexBefore" ]] || fail "finding: index changed"
marker=$clone/.git/carly-sync.stopped
[[ -f $marker ]] || fail "finding: no stop marker"
grep -q 'carly/hosts/testhost/memory/2026-01-03.md' "$marker" || fail "finding: marker does not name the file"
! grep -qF "$body" "$marker" || fail "finding: marker holds the secret"
[[ $out != *"$body"* ]] || fail "finding: log holds the secret"
rm "$clone/carly/memory/2026-01-03.md"
if run >/dev/null; then fail "stopped: exit 0"; fi
[[ $(tip) == "$before" ]] || fail "stopped: committed"
rm "$marker"
run >/dev/null || fail "resumed: non-zero exit"
[[ $(git -C "$clone" diff-tree --no-commit-id --name-only -r HEAD) == "carly/MEMORY.md" ]] || fail "resumed: wrong commit"

# A merge in progress or a held lock skips the run.
echo "later" >>"$clone/carly/MEMORY.md"
before=$(tip)
touch "$clone/.git/MERGE_HEAD"
run >/dev/null || fail "busy: non-zero exit"
[[ $(tip) == "$before" ]] || fail "busy: committed"
rm "$clone/.git/MERGE_HEAD"
exec 8>"$clone/.git/carly-sync.lock"
flock 8
run >/dev/null || fail "locked: non-zero exit"
[[ $(tip) == "$before" ]] || fail "locked: committed"
exec 8>&-

noRemoteContact final
echo "carly-memory-sync: all cases passed"
