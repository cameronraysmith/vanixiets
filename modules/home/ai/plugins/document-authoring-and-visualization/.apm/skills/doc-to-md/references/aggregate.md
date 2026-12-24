# The subtree aggregate

Read this when the invocation passes `--aggregate`.

## Add to the aggregate

Fetch from the local path, so that the new repository need not be published first.
Skip the LFS smudge filter, or the working tree ends up with pointers and blobs that do not match.

```bash
cd <aggregate-path>
export GIT_LFS_SKIP_SMUDGE=1
git remote add <repo-name> ~/projects/<workspace>/<repo-name> 2>/dev/null || true
git fetch <repo-name> main
git update-index -q --refresh
git subtree add --prefix=<repo-name> <repo-name> main -m "subtree: add <repo-name>"
unset GIT_LFS_SKIP_SMUDGE
```

The aggregate's `README.md` sorts its repositories into topical categories, each a heading, a brief description and a table.
Read it, and add a row to the category that fits the document's subject, in order of year:

```markdown
| `<repo-name>` | Authors (Year). Title. |
```

Where none fits, add a category with a description of one or two sentences, at a logical place.
Move an existing entry to another category only when the new one shows it to be misplaced, which is rare.

Commit the README apart from the subtree:

```bash
cd <aggregate-path> && git add README.md && git commit -m "docs: add <repo-name> to README"
```

## Publish the aggregate

Run this only after the user's explicit confirmation in Phase 6, and after the repository itself exists on GitHub.
The remote changes from the local path to the GitHub URL, for later `git subtree pull` and `push`.
GitHub's GH008 hook rejects a push with LFS pointers whose objects the target repository does not have yet, so transfer the objects before the refs:

```bash
cd <aggregate-path>
git remote set-url <repo-name> "https://github.com/<owner>/<repo-name>.git"

cd ~/projects/<workspace>/<repo-name>
git remote add aggregate "https://github.com/<owner>/<aggregate-repo-name>.git" 2>/dev/null || true
git lfs push aggregate --all

cd <aggregate-path>
git push github main
git lfs ls-files --include="<repo-name>/**" | wc -l
```

The last command counts the new repository's LFS files in the aggregate; it must equal the count of `git lfs ls-files` in the repository itself.
