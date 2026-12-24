---
name: preferences-git-history-cleanup
description: Git history cleanup patterns for rewriting, squashing, and reorganizing commit history. Load when cleaning up branch history before merge.
---

# git history cleanup

Turn a branch into commits that each make one logical change and build, in dependency order, with a conventional message that fits the diff.
Do it only when asked.

This is for git-native mode.

- Where `.jj/` exists, do not run `git rebase` or `git revise` in the checkout; use `jj-history-cleanup`.
- Where `gitbutler/workspace` is checked out, use `but move`, `but squash`, `but reword` and `but undo`.

Mode detection is in `preferences-git-version-control` §"Commit behavior override".

## Which tool

Prefer `git revise` for a linear branch without expected conflicts: it rewrites in memory, does not touch the working tree, and one `git reset <old-tip>` undoes it.
Use `git rebase` when conflicts are likely, when commits are dropped, or for `--exec`.

- Reword one commit: `git revise <commit> -m "new message"`.
  A plain `git revise <commit>` also folds the staged changes into that commit; add `--no-index` when you mean only the message.
- `git revise` refuses a todo list from which a commit is missing. It cannot drop one; fold it into another or use rebase.
- Signing configured but the key not available: `git revise --no-gpg-sign`.

## Without an editor

Never run `git rebase -i` or `git revise -i` without `GIT_SEQUENCE_EDITOR`, nor a reword or squash without `GIT_EDITOR`; they hang.

Fixups need no todo list: `git commit --fixup=<commit>`, then `git rebase --autosquash <base>` without `-i`.

For any other order, write a script.
git passes it the path of the todo file and reads that file afterwards, so a command that only prints the new order (`tac`, a bare `awk`) changes nothing and the rebase still reports success.

```bash
todo=$(mktemp)
cat > "$todo" <<'EOF'
#!/bin/sh
# lines are oldest first: fold 3 into 2, move 1 after them, drop 4
awk '{l[NR] = $0} END {
  sub(/^pick/, "fixup", l[3]); sub(/^pick/, "drop", l[4])
  print l[2]; print l[3]; print l[1]; print l[4]
}' "$1" > "$1.new" && mv "$1.new" "$1"
EOF
chmod +x "$todo"
GIT_SEQUENCE_EDITOR="$todo" git rebase -i HEAD~4
```

- The script must print every line it wants to keep; a commit whose line is missing is dropped without a warning.
- A `fixup` line follows its target directly.
- One `GIT_EDITOR` serves every `reword` in the run and gives them all the same message. Reword one by one with `git revise -m`.
- Do structure first and messages afterwards, in separate runs.

## Check

Before you start, keep the old tip under a name: `git branch <branch>-before`. Delete it when the result has landed.
Afterwards `git diff <old-tip> HEAD` is empty, or shows exactly what you dropped on purpose, and `git rebase --exec '<build and test>' <base>` passes on every commit.
`git reset --hard <old-tip>` goes back, but it discards uncommitted work too.
