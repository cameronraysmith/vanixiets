---
name: dependency-source-acquisition
description: Resolve a named repository to a local copy before reasoning about it, and acquire one when missing. Covers two lookup kinds, maintained repositories under ~/projects/<repo> and reference repositories under $(ghq root) via ghq. Use whenever a repository is named in a task, when about to state a substantive technical claim grounded in a project's source, options, defaults, API, or upstream documentation, when resolving a package's source-repository URL from cargo/uv/bun/nix metadata, when a "(see local)" marker is appended to a name, or when given a GitHub file, issue, or PR URL.
---

# Dependency source acquisition

## When to fire

When a repository is named, or a technical claim is about to rest on a project's source, options, defaults, API or documentation, look for a local copy first.
Skip that only for a reason you state.
Then read the whole tree with `rg`, `fd` and file reads instead of fetching single files through an API: call sites and conventions show only there.

1. **Settle the organisation.** `owner/repo` or a forge URL does; for a bare name, `gh search repos <name>`. If more than one plausible match is left, ask which one is meant.
2. **Settle the kind.** A repository we release or commit to is maintained, one we only read is a reference.

## Maintained-repo lookup

They live under `~/projects/<repo>/`, sometimes deeper, and the name can have a variant such as `<repo>.jl` or `<repo>-rs`.

1. `zoxide query -l --base-dir ~/projects <repo>`. A miss proves nothing, because zoxide learns only directories somebody entered with `cd`.
2. If that gives no candidate that passes step 3: `fd -t d -d 4 '^<repo>$' ~/projects`.
3. Always check a candidate's origin with `git -C <candidate> remote -v`; short names collide.
4. On a hit the local path is the source of truth: use it in prompts and texts. If step 1 did not list it, `zoxide add <path>`.
5. On a miss, tell the person, propose the command, and pause this thread until the clone is there or they name another path:
   - `git clone <url> ~/projects/<repo>/` where they can push to it;
   - `gh repo fork <org>/<repo> --clone -- ~/projects/<repo>/` where they contribute through a fork.

Do not quietly fall back to web tools instead; they are right only for what lives on the web, such as release notes, issue discussions and blog posts.
Never ask the person to clone a reference repository into `~/projects/`; acquire it yourself.

## Reference-repo lookup

`ghq` clones into `$(ghq root)/<host>/<owner>/<repo>`.
Never write the root out: it is `~/ghq` by default, and another path on a host whose accounts share one tree.

```bash
ghq list -p <name>    # full paths of the copies whose name contains <name>; -e for an exact match
ghq-sync <url>        # on a miss: shallow clone without old file contents, registered with zoxide
```

- `ghq list -p` decides whether a copy exists, because it reads the file system. `zoxide query -l <name>` is only a shortcut whose hits are checked against it. Register a copy zoxide did not know with `zoxide add <path>`.
- `ghq-sync` is a script around `ghq`, not part of it. Where it is missing: `ghq get --shallow --partial blobless --no-recursive <host>/<owner>/<repo>`, then `zoxide add <path>`, and git itself to update or deepen.
- Take the canonical upstream; a personal fork only when a contribution to that upstream is expected.
- `ghq list` is the catalogue. Keep no list of your own.

**Read at the revision that is pinned.** The clone stands at upstream's latest commit, which is usually another one, and then every line you cite is wrong.

| You need | Command |
|---|---|
| the newest commits | `ghq-sync -u <path-or-owner/repo>` |
| every tag | on a shared tree `ghq-sync -u --tags <path-or-owner/repo>`, elsewhere `git fetch --tags` in the clone |
| the files of another revision | `ghq-sync --hydrate <rev> <path-or-owner/repo>`; the commit must be in the clone, so fetch a tag first |
| `git show <rev>` | hydrate `<rev>` and each parent: `<rev>^1`, and `<rev>^2` for a merge |
| `git diff A B` | hydrate `A` and `B` |
| all history, blame, submodules | `ghq-sync --full <host>/<owner>/<repo>`, at the cost of every file version; `ghq get -u` does not do this |
| only the older commits | `ghq-sync --deepen 1000000 <path>`, never a smaller number |

Hydrating is needed on a shared tree; elsewhere git fetches missing file contents by itself when the host is online.
A smaller depth can hide history the clone already had, because git marks the commits at the new depth as boundaries even where it holds what lies below.

To change a reference repository, clone it: `git clone <path> ~/projects/<repo>`.

Read [references/shared-tree.md](references/shared-tree.md) when `~/ghq` is a link to a tree several accounts share, when a git command in a copy fails with `not allowed`, `Permission denied` or `cannot use bare repository`, or when `ghq-sync -u` reports `Not possible to fast-forward`.

## The `(see local)` marker

When the person appends `(see local)`, `(see local clone)` or `(local)` to a name, the lookup is unconditional: do not answer from general knowledge, do not use web tools, do not ask whether a clone exists.
On a miss, do what the lookup for that kind says: ask for the clone of a maintained repository, or acquire the reference repository.

## GitHub URL handling

- A file URL (`https://github.com/org/repo/blob/ref/path#L119-L131`): look up `repo`, then read those lines at that ref.
- An issue or pull request: `gh issue view <n> -R org/repo`, `gh pr view <n> -R org/repo`.

## Resolving a source URL

From a package name to its repository, in this order: the package manager's metadata or lockfile that is already local, which is offline and matches the installed version; the registry; a web or `gh` search.
Read [references/ecosystems.md](references/ecosystems.md) for Nix flake inputs, cargo, bun and uv.

Normalise the URL: strip a `git+` prefix, turn `git@host:owner/repo` and `ssh://` into `https://host/owner/repo`, drop `.git`, a `/tree/...` path and a `?...` or `#...` suffix.
Then start again with `ghq list -p`.
