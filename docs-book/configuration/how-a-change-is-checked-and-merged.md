# How a change is checked and merged

Every change goes the same way: a pull request, the checks, a queue, and `main`.
No person has to approve it, so what the checks do not see, nobody may see.

## The way of a change

1. **You propose it** with a [pull request](../set-up/set-up-a-new-mac.md#submit-the-change). Before that, the hooks of your clone have formatted each commit and looked for secrets in it.
2. **nixbot builds it.** Our [build service](the-build-service.md) builds all checks, among them the configuration of each of our computers.
3. **The queue tests it with others.** The merge queue, gitea-mq, puts the waiting changes together and has the result built once more.
4. **`main` moves** to exactly the state that was tested. A change that fails or that conflicts with another leaves the queue.

**All of this is public**, from the moment you push your branch.

No computer has changed yet.
The servers take [a signed release](release-to-the-servers.md), and a Mac takes it when its owner [updates it](../set-up/set-up-a-new-mac.md#update-the-mac), or with a release if it follows them.

## When a check fails

`gh pr checks <number>` lists the checks of a pull request with their state.

| Check | What it does | When it fails |
|---|---|---|
| `nixbot/nix-eval` | reads the configuration | Usually a mistake in a `.nix` file. The log names file and line. |
| `nixbot/nix-build` | builds all checks | [Read the log](#read-the-log), and build the one that failed on your computer. |
| `nixbot/effects` | builds the programs that publish after a merge, and runs none | Read its log as for a build. |
| `gitea-mq` | the merge queue | It waits until the change is in the queue. Its text says where it stands. |

### Read the log

Follow the link of the check to nixbot's page, or read it in the terminal:

```bash
nixbot-logs builds --pr <number>
nixbot-logs failures
```

The second command prints the log of everything that failed in the newest build.
Then build the same check yourself:

```bash
nix build -L .#checks.<system>.<name>
```

A check for `aarch64-darwin` runs on a Mac, and one for `x86_64-linux` on a Linux computer; from our Macs Nix sends it there by itself.

### Repair it, or try it again

- **The change is wrong:** add a commit and push it.
- **The check failed by chance**, such as a browser test on a busy Mac: sign in on nixbot's page and start the build again. A new commit alone helps only if it changes a file, because nixbot keeps the result of files that it knows.
- **No check for macOS runs:** they need one of our Macs, and while none is awake, [nothing with a new one can be merged](the-build-service.md#checks-for-macos).

### The queue stands still

After a restart of nixbot, the queue can wait for a result that never comes, although the build on nixbot's page is green.
Take the pull request out and put it back:

```bash
gh pr merge <number> --disable-auto
gh pr merge <number> --auto --rebase
```

The queue's own page, `https://mq.scientistexperience.net`, opens only in our private network.

## Merging a pull request

**Your own.** This puts it into the queue, which merges it once the checks have passed:

```bash
gh pr merge <number> --auto --rebase
```

**No check looks at who signed a commit**, or reads its message.
So whoever may push here can have anything merged that builds.

**Updates from Renovate.**
The robot Renovate looks for new versions every hour and opens pull requests.
None of them is merged by itself at present.
Read what changed, and put the good ones into the queue:

```bash
gh-queue-open-prs -n -R sciexp/vanixiets
gh-queue-open-prs -R sciexp/vanixiets --only 12@1a2b3c4d
```

The first command only reports.
In the second, `12` is the pull request and `1a2b3c4d` the commit that you have read; if the pull request has moved since, nothing is queued.

Read these with more care, because they run with a key, build everything here, or publish:

- a change of `bun.lock`
- the inputs `nixbot`, `gitea-mq`, `clan-core`, `niks3`, `sops-nix`, `tincr`, `iets`, `nix-grpc-store` and `hermes-agent`
- an update for which the page "Dependency Dashboard" asks for an approval

**Pull requests from outside.**
nixbot does not build them until somebody with write access approves that.
**Do not press Approve there:** it holds for every later commit of that pull request too, and not only for the one that you have read.
Read the commit, and propose it as a change of your own, with its author's name.

## Secrets and the checks

A check never receives a secret.
Publishing the website and the packages needs some, so it happens only after the merge, by programs as they stand on `main`.
A pull request cannot give itself the right to run them: nixbot reads that setting from `main`.
