# A shared reference tree, and updates that fail

On some hosts all accounts share one `$(ghq root)`, such as `/var/lib/ghq`, and `~/ghq` is a link to it.
`ghq list -p` then prints the root's real path (`/private/var/lib/ghq` on macOS).

## What you can and cannot do there

One account writes the tree; to you it is read-only.

- **Works, carried out by the writer for you:** `ghq get` and every form of `ghq-sync`. Name a repository as `owner/repo`, `host/owner/repo`, a URL or a path; a bare name is refused.
- **Fails by design with a permission error:** editing a file, setting configuration, `git gc`.
- **Fails with `transport '<scheme>' not allowed`:** every git command that needs the network, such as `git fetch`, `git ls-remote origin` and `git remote show origin`. Run `git ls-remote <url>` from outside the tree. `ghq-sync --audit` compares the copies with GitHub and changes nothing.
- **The same message with `could not fetch <oid> from promisor remote`:** the clone lacks file contents your read needs. Hydrate the revisions it compares, as the table in `SKILL.md` says.
- **Git LFS files are three-line pointers.** Fetch the content from the upstream host if you need it.
- **lazygit does not fetch at start-up:** the root's `.lazygit.yml` turns off that one setting and leaves the rest of yours.
- **`cannot use bare repository`:** on these hosts git, in every repository, refuses a bare repository it finds from the current directory. Name it: `git --git-dir=<path>` or `GIT_DIR=<path>`.

## What an update brings

After an update, a deepen or a fetch of tags, the writer also fetches the file contents that the diffs of the new commits need, for branches and remote-tracking branches, merges included.
The exceptions need `ghq-sync --hydrate`:

- a commit that only a tag reaches, until a branch reaches it: `ghq-sync --hydrate <tag>`;
- an answer with `history not hydrated`: more than 100,000 files were missing, or the clone records no filter;
- an answer with `history hydrate failed`;
- commits that were there before the writer first recorded the clone's refs.

The request itself succeeds or fails regardless of these.
What a request left undone because it was stopped after its fetch, the next update or deepen of that clone completes.

A tag that upstream moved moves in the copy, and the answer names it (`tag moved upstream: …`, or `tag re-made upstream: …` for an annotated tag made again at the same commit).
A tag that upstream deleted stays.

## Waiting and logs

Requests for one repository run one after another.
A waiting one prints `ghq-writer: waiting up to 3600 s for <repository>, in use by another request (…)` and gives up after that with exit status 75; try again later.

The writer logs each request without its target, with `exit status=`, `duration=`, `history=` and, after a failure, `reason:`.
On Linux: `sudo journalctl -u 'ghq-writer@*'`.
On macOS: `/var/log/ghq-writer/writer.log`, which the tree's readers can read.

## `Not possible to fast-forward`

Look for the line `shallow boundary between the local branch and upstream's: <path> (…)` in the output of `ghq-sync -u`.

1. **With that line:** `ghq-sync --deepen 1000000 <path>`, then `ghq-sync -u <path>`. On a large copy the deepen takes long, because it fetches the commits and trees of the whole history.
2. **The update fails again without the line:** upstream rewrote its branch, and the boundary was not the cause.
3. **The line is still there after `deepened: <path>`:** the history is deeper than that. `ghq-sync --full <path>` repairs it, at the cost of every file version.
4. **The deepen printed `failed: <path>`:** it did not finish, and the line says nothing about the depth.
   - Stopped by the writer's limit of one hour per command, it normally leaves the history as it was and can be run again, from the start.
   - If git had to be killed, `.git/shallow.lock` can remain. Each deepen of that copy, and a fetch of tags, then fails with `Unable to create '<path>/.git/shallow.lock': File exists.` The tree's administrator removes the file once no git runs there.

`ghq-sync --full` that prints `failed: <path>` leaves the clone partial, with its settings as they were.
