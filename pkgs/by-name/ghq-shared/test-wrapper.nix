{
  runCommand,
  bash,
  coreutils,
  git,
  ghq,
  ghq-sync,
  ghq-shared,
}:
# Delegation depends only on the caller's effective ghq root: plain nixpkgs ghq
# unless that root resolves to the shared root, including through a symbolic
# link to it (darwin's /var is one). The built wrapper runs with only its fixed
# host paths (ghq's directory on its PATH, the writer client, the shared root)
# pointed into the sandbox.
runCommand "ghq-shared-test-wrapper"
  {
    nativeBuildInputs = [ git ];
  }
  ''
    set -euo pipefail
    work=$(mktemp -d)
    mkdir -p "$work/shared" "$work/other" "$work/home" "$work/real"
    ln -s "$work/shared" "$work/shared-link"
    printf '#!${bash}/bin/bash\necho "real $*"\n' > "$work/real/ghq"
    printf '#!${bash}/bin/bash\necho "client $*"\ncase "$*" in *fail*) exit 3 ;; esac\n' > "$work/client"
    chmod +x "$work/real/ghq" "$work/client"
    cp ${ghq-shared}/bin/ghq "$work/ghq"
    chmod u+w "$work/ghq"
    substituteInPlace "$work/ghq" \
      --replace-fail ${ghq}/bin "$work/real" \
      --replace-fail ${ghq-shared}/libexec/ghq-shared/ghq-writer-client "$work/client" \
      --replace-fail shared_root=/var/lib/ghq "shared_root=$work/shared-link"

    export HOME="$work/home" GIT_CONFIG_NOSYSTEM=1
    unset GHQ_ROOT
    # expect STATUS OUTPUT ARGS...: ghq ARGS exits STATUS printing exactly OUTPUT;
    # expect_sync is the same for ghq-sync.
    expect() { expect_run "$work/ghq" "$@"; }
    expect_sync() { expect_run ${ghq-sync}/bin/ghq-sync "$@"; }
    expect_run() {
      local cmd=$1 want_status=$2 want=$3 got status=0
      shift 3
      got=$("$cmd" "$@" 2>&1) || status=$?
      if [ "$status" != "$want_status" ] || [ "$got" != "$want" ]; then
        printf 'FAIL: %s %s -> exit %s:\n%s\nwant exit %s:\n%s\n' "''${cmd##*/}" "$*" "$status" "$got" "$want_status" "$want"
        exit 1
      fi
      echo "ok: ''${cmd##*/} $* -> exit $status"
    }
    nl=$'\n'
    bare="ghq: name the repository as owner/repo, host/owner/repo, a URL, or a path (for example .)"

    echo "case: ghq.root unset"
    expect 0 "real get github.com/a/b" get github.com/a/b
    expect 0 "real create x" create x
    expect 0 "real get -u llm-agents.nix" get -u llm-agents.nix
    expect_sync 0 "would run: ghq get --shallow --partial blobless --no-recursive -P -u llm-agents.nix" -n -u llm-agents.nix

    echo "case: ghq.root another path"
    git config --global ghq.root "$work/other"
    expect 0 "real get github.com/a/b" get github.com/a/b
    expect 0 "real rm x" rm x

    echo "case: ghq.root the shared root, by its real path"
    git config --global ghq.root "$work/shared"
    expect 0 "client get --lazy github.com/a/b" get --shallow --partial blobless github.com/a/b
    expect 0 "real list" list
    expect 2 "ghq: create is unavailable: this host's ghq tree is shared and only its writer account changes it" create x
    expect 3 "client get github.com/a/fail''${nl}client get github.com/a/b" get github.com/a/fail github.com/a/b

    echo "case: a bare repository name is refused on a shared tree, before the writer"
    expect 2 "$bare" get -u llm-agents.nix
    expect 2 "$bare" get numtide/llm-agents.nix llm-agents.nix
    expect 2 "$bare" get <<<llm-agents.nix
    expect 0 "client get --update numtide/llm-agents.nix" get -u numtide/llm-agents.nix
    expect 0 "client get https://github.com/numtide/llm-agents.nix" get https://github.com/numtide/llm-agents.nix

    echo "case: a directory under the shared root names its repository"
    mkdir -p "$work/shared/github.com/o/r/.git" "$work/shared/github.com/o/r/sub/dir" "$work/outside"
    (cd "$work/shared/github.com/o/r" && expect 0 "client get --update github.com/o/r" get -u .)
    (cd "$work/shared/github.com/o/r/sub/dir" && expect 0 "client get github.com/o/r" get .)
    # bin/ghq puts every program it runs on its own PATH, so it needs none from its caller.
    (cd "$work/shared/github.com/o/r/sub/dir" && PATH= expect 0 "client get github.com/o/r" get .)
    # Its runtimeInputs come first on its PATH, so a failing dirname is put in their
    # place in a copy: the walk up to the repository stops, and the name is refused as
    # one with no repository under the root.
    mkdir -p "$work/no-dirname"
    ln -s ${coreutils}/bin/realpath "$work/no-dirname/realpath"
    printf '#!${bash}/bin/bash\nexit 1\n' > "$work/no-dirname/dirname"
    chmod +x "$work/no-dirname/dirname"
    sed "s|${coreutils}/bin|$work/no-dirname|" "$work/ghq" > "$work/ghq-no-dirname"
    chmod +x "$work/ghq-no-dirname"
    (cd "$work/shared/github.com/o/r/sub/dir" \
      && expect_run "$work/ghq-no-dirname" 2 "ghq: . is not inside a repository under $work/shared-link" get .)
    expect 0 "client get github.com/o/r" get "$work/shared/github.com/o/r/sub"
    expect 0 "client get github.com/o/r" get "$work/shared-link/github.com/o/r/sub"
    expect 2 "ghq: $work/outside is outside the shared ghq root $work/shared-link" get "$work/outside"
    expect 2 "ghq: $work/outside is outside the shared ghq root $work/shared-link" get github.com/a/b "$work/outside"
    (cd "$work/outside" && expect 2 "ghq: . is outside the shared ghq root $work/shared-link" get .)
    expect 2 "ghq: $work/shared/github.com is not inside a repository under $work/shared-link" get "$work/shared/github.com"
    (cd "$work/shared/github.com/o" && expect 0 "client get github.com/o/r" get r)

    echo "case: a submodule's working tree names its superproject"
    mkdir -p "$work/shared/github.com/o/r/mod/dir" "$work/shared/github.com/o/r/.git/modules"
    git init -q --separate-git-dir "$work/shared/github.com/o/r/.git/modules/mod" "$work/shared/github.com/o/r/mod"
    (cd "$work/shared/github.com/o/r/mod/dir" && expect 0 "client get github.com/o/r" get .)

    echo "case: ghq-sync names the repository for a directory under ghq root"
    for dir in sub mod/dir; do
      got=$(cd "$work/shared-link/github.com/o/r/$dir" && GHQ_ROOT="$work/shared-link" ${ghq-sync}/bin/ghq-sync -n -u .)
      want="would run: ghq get --shallow --partial blobless --no-recursive -P -u github.com/o/r"
      [ "$got" = "$want" ] || { echo "FAIL: ghq-sync in $dir -> '$got', want '$want'"; exit 1; }
      echo "ok: ghq-sync -n -u . in $dir -> $got"
    done

    echo "case: ghq-sync on a shared tree refuses a bare repository name"
    GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" expect_sync 2 "$bare" -u llm-agents.nix
    GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" expect_sync 2 "$bare" -n -u llm-agents.nix
    GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" expect_sync 0 \
      "would run: ghq get --shallow --partial blobless --no-recursive -P -u numtide/llm-agents.nix" -n -u numtide/llm-agents.nix

    echo "case: ghq-sync --tags applies to fetch mode only"
    usage=$(${ghq-sync}/bin/ghq-sync --help)
    for mode in "--deepen 1" --full "--hydrate v1"; do
      status=0
      got=$(GHQ_ROOT="$work/shared-link" ${ghq-sync}/bin/ghq-sync --tags $mode github.com/o/r 2>&1) || status=$?
      want="error: --tags cannot be combined with --deepen, --full or --hydrate''${nl}''${nl}$usage"
      if [ "$status" != 2 ] || [ "$got" != "$want" ]; then
        printf 'FAIL: ghq-sync --tags %s -> exit %s:\n%s\n' "$mode" "$status" "$got"
        exit 1
      fi
      echo "ok: ghq-sync --tags $mode -> exit 2"
    done

    echo "case: ghq-sync --hydrate hands a revision to the writer and refuses anything else"
    M="$work/shared/github.com/o/r/mod"
    GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" expect_sync 0 "client hydrate v1.2~1 $M" --hydrate v1.2~1 "$M"
    GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" expect_sync 0 "would hydrate v1.2: $M" -n --hydrate v1.2 "$M"
    for rev in a..b -x 'HEAD@{1}' HEAD:f ""; do
      status=0
      got=$(GHQ_ROOT="$work/shared-link" GHQ_SYNC_DELEGATE="$work/client" ${ghq-sync}/bin/ghq-sync --hydrate "$rev" "$M" 2>&1) || status=$?
      want="error: --hydrate requires a ref or object name, optionally with ~N or ^N: $rev''${nl}''${nl}$usage"
      if [ "$status" != 2 ] || [ "$got" != "$want" ]; then
        printf 'FAIL: ghq-sync --hydrate %s -> exit %s:\n%s\n' "$rev" "$status" "$got"
        exit 1
      fi
      echo "ok: ghq-sync --hydrate '$rev' -> exit 2"
    done

    echo "case: ghq-sync --audit reports drift from GitHub's answers and changes nothing"
    A="$work/audit/github.com"
    for repo in old/repo dup/old dup/new gone/repo arch/repo NixOS/pkgs o/drift; do
      git init -q -b main "$A/$repo"
      git -C "$A/$repo" config remote.origin.fetch +refs/heads/main:refs/remotes/origin/main
    done
    git -C "$A/o/drift" config remote.origin.fetch +refs/heads/master:refs/remotes/origin/master
    # A fake gh: a token, and for each aliased repository() in the query the answer a
    # renamed, transferred, deleted, archived, case-only or drifted repository gets.
    mkdir -p "$work/gh-bin"
    cat > "$work/gh-bin/gh" <<'GH'
    #!${bash}/bin/bash
    if [ "$1 $2" = "auth token" ]; then echo token; exit 0; fi
    query=""
    for arg in "$@"; do case "$arg" in query=*) query=''${arg#query=} ;; esac; done
    out='{"data":{' sep=""
    while [[ "$query" =~ r([0-9]+):repository\(owner:\"([^\"]+)\",name:\"([^\"]+)\"\)(.*) ]]; do
      alias=r''${BASH_REMATCH[1]} name=''${BASH_REMATCH[2]}/''${BASH_REMATCH[3]} query=''${BASH_REMATCH[4]}
      case "$name" in
        old/repo) answer='{"nameWithOwner":"new/repo","isArchived":false,"defaultBranchRef":{"name":"main"}}' ;;
        dup/old) answer='{"nameWithOwner":"dup/new","isArchived":false,"defaultBranchRef":{"name":"main"}}' ;;
        gone/repo) answer=null ;;
        arch/repo) answer='{"nameWithOwner":"arch/repo","isArchived":true,"defaultBranchRef":{"name":"main"}}' ;;
        NixOS/pkgs) answer='{"nameWithOwner":"nixos/pkgs","isArchived":false,"defaultBranchRef":{"name":"main"}}' ;;
        *) answer="{\"nameWithOwner\":\"$name\",\"isArchived\":false,\"defaultBranchRef\":{\"name\":\"main\"}}" ;;
      esac
      out+="$sep\"$alias\":$answer" sep=,
    done
    echo "$out}}"
    exit 1
    GH
    chmod +x "$work/gh-bin/gh"
    before=$(find "$work/audit" -printf '%p %m %T@\n' | sort)
    got=$(GHQ_ROOT="$work/audit" PATH="$work/gh-bin:$PATH" ${ghq-sync}/bin/ghq-sync --audit 2>&1)
    for want in \
      "renamed: github.com/old/repo -> github.com/new/repo (relocate the clone without fetching it again)" \
      "renamed: github.com/dup/old -> github.com/dup/new (the new path is already cloned; retire the old one)" \
      "missing: github.com/gone/repo (deleted or private upstream; keep it, it may be the only copy)" \
      "archived: github.com/arch/repo (upstream is read-only; it will not change)" \
      "case: github.com/NixOS/pkgs is github.com/nixos/pkgs upstream" \
      "default branch: github.com/o/drift follows master, upstream default is main (ghq-sync -u github.com/o/drift follows it)" \
      "audit: 7 repositories checked, 6 with findings; nothing was changed"; do
      case "$got" in *"$want"*) ;; *) printf 'FAIL: ghq-sync --audit lacks %s in:\n%s\n' "$want" "$got"; exit 1 ;; esac
    done
    case "$got" in *"mv -n -- $A/old/repo $A/new/repo"*) ;; *) printf 'FAIL: no relocate command in:\n%s\n' "$got"; exit 1 ;; esac
    [ "$(find "$work/audit" -printf '%p %m %T@\n' | sort)" = "$before" ] || { echo "FAIL: ghq-sync --audit changed the tree"; exit 1; }
    echo "ok: ghq-sync --audit"
    got=$(GHQ_ROOT="$work/audit" PATH="$(dirname "$(command -v git)"):/usr/bin:/bin" ${ghq-sync}/bin/ghq-sync --audit 2>&1) \
      || { echo "FAIL: ghq-sync --audit without gh exited non-zero: $got"; exit 1; }
    [ "$got" = "audit: no GitHub token (install gh and run: gh auth login); nothing was checked" ] \
      || { echo "FAIL: ghq-sync --audit without gh: $got"; exit 1; }
    echo "ok: ghq-sync --audit without a token"

    echo "case: a failed deepen prints git's error after its one failed: line"
    git init -q -b master "$work/deepen-up"
    for i in 1 2 3; do git -C "$work/deepen-up" -c user.name=t -c user.email=t@t commit -q --allow-empty -m "c$i"; done
    mkdir -p "$work/deepen-root/github.com/o"
    git clone -q --depth 1 "file://$work/deepen-up" "$work/deepen-root/github.com/o/deep"
    D=$(cd "$work/deepen-root/github.com/o/deep" && pwd -P)
    touch "$D/.git/shallow.lock"
    status=0
    got=$(GHQ_ROOT="$work/deepen-root" GHQ_SYNC_NO_ZOXIDE=1 ${ghq-sync}/bin/ghq-sync --deepen 1 "$D" 2>&1) || status=$?
    case "$status:$got" in
      "0:failed: $D''${nl}fatal: Unable to create '$D/.git/shallow.lock': File exists."*) ;;
      *) printf 'FAIL: a deepen with a leftover shallow.lock -> exit %s:\n%s\n' "$status" "$got"; exit 1 ;;
    esac
    [ "$(grep -c '^failed:' <<<"$got")" = 1 ] || { printf 'FAIL: failed: printed more than once:\n%s\n' "$got"; exit 1; }
    echo "ok: ghq-sync --deepen with a leftover shallow.lock prints git's error"
    rm "$D/.git/shallow.lock"
    GHQ_ROOT="$work/deepen-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "deepened: $D" --deepen 1 "$D"

    echo "case: a promote makes every ref's objects present, moves a tag upstream moved and keeps a deleted one"
    # An upstream with a branch side, tagged t-side and not merged, and a tag v1 on master.
    P="$work/promote-root/github.com/o"
    mkdir -p "$P" "$work/promote-src"
    pup="$work/promote-up.git"
    git init -q -b master "$work/promote-src"
    commit() { printf '%s\n' "$2" > "$work/promote-src/$1"; git -C "$work/promote-src" add "$1"; git -C "$work/promote-src" -c user.name=t -c user.email=t@t commit -q -m "$2"; }
    commit f one; commit f two
    git -C "$work/promote-src" tag v1
    git -C "$work/promote-src" checkout -q -b side; commit g side; git -C "$work/promote-src" tag t-side
    git -C "$work/promote-src" checkout -q master
    git clone -q --bare "$work/promote-src" "$pup"
    git -C "$pup" config uploadpack.allowFilter true
    git -C "$pup" config uploadpack.allowAnySHA1InWant true
    git -C "$pup" update-ref -d refs/heads/side
    # The writer runs ghq-sync with git and coreutils alone on its PATH; so do these promotes.
    wpath="$(dirname "$(command -v git)"):$(dirname "$(command -v cat)")"
    # A blobless copy that fetched the tags, so t-side's commit and tree are present and its blob is not.
    blobless() {
      git clone -q --filter=blob:none --no-tags "file://$pup" "$P/$1"
      git -C "$P/$1" fetch -q --no-tags origin 'refs/tags/*:refs/tags/*'
      (cd "$P/$1" && pwd -P)
    }
    missing() { git -C "$1" --no-lazy-fetch rev-list --objects --all --missing=print | grep -c '^?' || true; }
    whole() {
      [ "$(missing "$1")" = 0 ] && git -C "$1" --no-lazy-fetch show t-side:g >/dev/null 2>&1 \
        && [ -z "$(git -C "$1" config --get remote.origin.promisor)" ] \
        || { printf 'FAIL: %s is not whole after the promote: %s missing\n' "$1" "$(missing "$1")"; exit 1; }
    }
    C=$(blobless fresh)
    [ "$(missing "$C")" != 0 ] || { echo "FAIL: the fixture's copy must lack t-side's blob"; exit 1; }
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "promoted to full: $C" --full "$C"
    whole "$C"
    echo "ok: a promote fetches the objects of a tag no branch reaches"
    # A copy an earlier promote left with t-side's blob missing: the branches refetched, then the promisor settings removed.
    C=$(blobless holed)
    git -C "$C" config --unset remote.origin.partialclonefilter
    git -C "$C" fetch -q --refetch origin
    git -C "$C" config --unset remote.origin.promisor
    [ "$(missing "$C")" != 0 ] || { echo "FAIL: the fixture's promoted copy must lack t-side's blob"; exit 1; }
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "promoted to full: $C" --full "$C"
    whole "$C"
    echo "ok: promoting a promoted copy with a hole closes it"
    # A copy whose partial-clone source is a second remote, as a fork's upstream: once
    # nothing is missing the promote removes every remote's promisor settings and
    # extensions.partialclone, and its configuration makes it a full clone.
    C=$(blobless second)
    git -C "$C" remote add upstream "file://$pup"
    git -C "$C" config remote.upstream.promisor true
    git -C "$C" config remote.upstream.partialclonefilter blob:none
    git -C "$C" config extensions.partialclone upstream
    git -C "$C" fetch -q upstream
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "promoted to full: $C" --full "$C"
    whole "$C"
    left=$(git -C "$C" config --get-regexp '^(remote\..*\.(promisor|partialclonefilter)|extensions\.partialclone)$' || true)
    [ -z "$left" ] || { printf 'FAIL: a promoted copy keeps partial-clone settings:\n%s\n' "$left"; exit 1; }
    echo "ok: a promote removes another remote's promisor settings once nothing is missing"
    # Upstream moves v1 and deletes t-side, whose commit it still holds unreachable: the
    # promote fetches t-side's blob by id.
    C=$(blobless moved)
    old=$(git -C "$C" rev-parse v1)
    side=$(git -C "$pup" rev-parse t-side)
    git -C "$pup" update-ref refs/tags/v1 "$(git -C "$pup" rev-parse master~1)"
    git -C "$pup" update-ref -d refs/tags/t-side
    new=$(git -C "$pup" rev-parse v1)
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 \
      "tag moved upstream: $C v1 ($old -> $new)''${nl}promoted to full: $C" --full "$C"
    [ "$(git -C "$C" rev-parse v1)" = "$new" ] && [ "$(git -C "$C" rev-parse t-side)" = "$side" ] \
      || { echo "FAIL: v1 must move to upstream's commit and t-side, deleted upstream, must stay"; exit 1; }
    whole "$C"
    echo "ok: a promote moves a tag upstream moved and keeps a tag upstream deleted"
    # A copy whose tag upstream deleted, its commit gone upstream too, cannot be made whole:
    # the promote fails and leaves the promisor settings as it found them.
    git -C "$pup" update-ref refs/tags/t-side "$side"
    C=$(blobless lost)
    git -C "$pup" update-ref -d refs/tags/t-side
    git -C "$pup" reflog expire --expire=now --all
    git -C "$pup" gc -q --prune=now
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "failed: $C" --full "$C"
    [ "$(git -C "$C" config --get remote.origin.promisor)" = true ] \
      && [ "$(git -C "$C" config --get remote.origin.partialclonefilter)" = blob:none ] \
      && git -C "$C" rev-parse -q --verify refs/tags/t-side >/dev/null \
      || { echo "FAIL: a promote that cannot make the copy whole must keep its promisor settings and tags"; exit 1; }
    echo "ok: a promote that cannot make the copy whole fails and keeps the copy partial"
    # An upstream the copy can no longer reach.
    C=$(blobless gone)
    mv "$pup" "$pup.away"
    PATH="$wpath" GHQ_ROOT="$work/promote-root" GHQ_SYNC_NO_ZOXIDE=1 expect_sync 0 "failed: $C" --full "$C"
    [ "$(git -C "$C" config --get remote.origin.promisor)" = true ] \
      && [ "$(git -C "$C" config --get remote.origin.partialclonefilter)" = blob:none ] \
      || { echo "FAIL: a promote whose upstream is unreachable must keep the promisor settings"; exit 1; }
    echo "ok: a promote whose upstream is unreachable fails and keeps the copy partial"

    echo "case: GHQ_ROOT overrides git configuration"
    GHQ_ROOT="$work/other" expect 0 "real get github.com/a/b" get github.com/a/b

    echo "case: writer unreachable fails, no fallback"
    printf '#!${bash}/bin/bash\necho unreachable >&2; exit 69\n' > "$work/client"
    expect 69 "unreachable" get github.com/a/b
    touch $out
  ''
