# Linear workspace safety gate

This is the hardest constraint in the entire linear project management hub.
Read it before proposing any Linear mutation, in this hub or in the openspec-linear-sync overlay.

## The gate

Never propose a Linear mutation until the correct personal-versus-work workspace is confirmed via `linear auth whoami`.
Confirm explicitly which workspace `whoami` reports before any create, update, transition, comment, or document write.
Optionally scope the check to a candidate workspace with `linear auth whoami --workspace <slug>`.

Every linear-cli read or mutation must pass an explicit workspace-selecting `--workspace <slug>`; refuse commands that do not expose that selector.
The command help was verified against 4.0.0 for `auth whoami`, `team list`, `project list`, `issue query`, `issue view`, `document list`, `issue create`, `issue update`, and `label list`; at 4.0.0 `--workspace <slug>` is a global option that every command accepts.
For `label list`, the label filter that shows only workspace-level labels is `--workspace-only`, so `--workspace <slug>` there selects the workspace like everywhere else.
Omitting the selector can resolve through environment or config credentials before reaching the credentials default, so do not rely on an ambient workspace.

Never run mutating `linear auth` commands (`linear auth login`, `linear auth logout`, `linear auth default`, `linear auth migrate`, or any auth subcommand that writes credentials).
Where credentials are managed declaratively, they can be a read-only (0400) inline `credentials.toml` rendered from an encrypted source (flat `<workspace> = "<api-key>"` keys plus a top-level `default = "<workspace>"`), and a mutating `linear auth` fails against that file; where the store is writable, it can change which workspace every later command reaches.
linear-cli also supports an OS-keyring credential mode (macOS Keychain via `/usr/bin/security`; Linux secret-tool/libsecret; Windows CredentialManager), so find out which mode is in use before concluding anything from an inline file that is present or missing.
Treat the auth surface as read-only: `linear auth whoami` confirms identity, nothing more.
The `whoami`, `default`, and `migrate` verbs are documented in `linear auth --help` and `linear skill show auth`, and the keyring-versus-plaintext credential modes in `linear auth login --help` (`--plaintext`) and `linear auth migrate --help`; the `credentials.toml` flat-key-plus-`default` format is parsed by `parse_credentials` in upstream `crates/linear-cli/src/auth/format.rs`, which at 4.0.0 also treats the only stored workspace as the default when `default` is absent; the separate `linear.toml`/`.linear.toml` project config is covered by `linear config --help` and checked offline by `linear config check`.

## Why the gate keys on confirmed credentials, not LINEAR_WORKSPACE

Do not key the gate on `LINEAR_WORKSPACE`.
It is the wrong lever because it is env-overridable and silently outranked by `--workspace` and the API-key tiers, not because of where it sits relative to the credentials default.

The credential precedence and the conflict error below are derived from linear-cli upstream source, not from `linear skill show`, which does not document them: at 4.0.0 the resolution chain and the conflict live in `resolve` in `crates/linear-cli/src/auth/resolve.rs`, the per-option source order in `crates/linear-cli/src/config/options.rs`, and the `.env` loading in `crates/linear-cli/src/config/dotenv.rs`, in the upstream schpet/linear-cli repository.
These were verified against 4.0.0 by reading that source at the release commit and by read-only `linear auth whoami` runs, noted per tier; re-check them against the pinned version on any linear-cli bump, since a reordering of the tiers would silently change which workspace a mutation hits.

The credential precedence has five tiers, highest first:

1. A nonempty `LINEAR_API_KEY` from the process environment, else from a loaded `.env` file (verified in source and by `whoami` runs with a dummy key in each place).
2. A nonempty `api_key` from the project config, then the global config; it wins over `--workspace` without any error (verified in source only).
3. The `--workspace <slug>` flag, resolved in the credentials store; an unknown explicit workspace fails with exit status 4 (`Workspace "<slug>" not found in credentials`) rather than falling back (verified in source and by a `whoami` run).
4. The `workspace` option: `LINEAR_WORKSPACE` from the process environment, then from a `.env` file, then project config, then global config; a nonempty result resolves in the credentials store and an unknown one fails the same way as tier 3 (verified in source and by `whoami` runs with `LINEAR_WORKSPACE` in the environment and in a `.env` file).
5. The `credentials.toml` `default` key, or the only stored workspace when the file stores exactly one (verified by a `whoami` run against an inline file with no selector, and in source for the single-workspace case).

`LINEAR_WORKSPACE` resolves at tier 4 — above the `credentials.toml` default but below `--workspace` and below the API-key tiers; a `whoami` run with a bogus `LINEAR_WORKSPACE` plus a valid `--workspace` reports the flag's workspace.
Because tier 4 sits under tier 3 and tiers 1-2, a `--workspace` flag or an `api_key` silently outranks whatever `LINEAR_WORKSPACE` names, and because it is an environment variable it can be set out from under you.
A gate keyed on `LINEAR_WORKSPACE` therefore gives a false sense of which workspace a mutation will actually hit.

The safe gate keys on `linear auth whoami` plus an explicit `--workspace`.
`whoami` reports the workspace that the resolved credentials actually authenticate against, after the full five-tier resolution, so confirming it closes the personal-versus-work ambiguity that `LINEAR_WORKSPACE` cannot.

## Pre-gate environment assertion

Before running the `linear auth whoami` gate, assert that both `LINEAR_API_KEY` and `LINEAR_WORKSPACE` are unset.
`LINEAR_API_KEY` is tier 1; without the selector it chooses the credentials, and with the selector it causes an error, so refuse to proceed while it is present.
linear-cli 4.0.0 refuses with exit status 2 and `Cannot use --workspace while LINEAR_API_KEY is set` when a nonempty `LINEAR_API_KEY` from the process environment or a `.env` file meets a nonempty `--workspace`, verified in upstream `resolve` in `crates/linear-cli/src/auth/resolve.rs` and by `whoami` runs with a dummy key; re-verify on a version bump.
`LINEAR_WORKSPACE` is tier 4 and env-overridable, so it too must be unset to keep the gate keyed on the explicit workspace and confirmed credentials.
The shell-env assertion is necessary but not sufficient: `load_env` reads `.env` from the working directory, or when that is absent from the repository root (the nearest ancestor holding `.git` or a `.jj` directory), and injects `LINEAR_*` keys the process environment does not already set into its process, invisible to a shell check; `LINEAR_IGNORE_ENV_FILE=1` turns that off.
This behavior and the `.env` parser accepting leading whitespace, an optional `export`, and whitespace around `=` were verified against 4.0.0 in `load_env` and `entry` in upstream `crates/linear-cli/src/config/dotenv.rs` and by `whoami` runs against a working-directory `.env` and a repository-root `.env`; the assertion below rejects those forms for both credential variables in both candidate files.

```bash
[ -z "${LINEAR_API_KEY:-}" ] || { echo "refuse: LINEAR_API_KEY is set and outranks the gate; unset it first" >&2; exit 1; }
[ -z "${LINEAR_WORKSPACE:-}" ] || { echo "refuse: LINEAR_WORKSPACE is set; unset it before the gate" >&2; exit 1; }
git_root=$(git rev-parse --show-toplevel 2>/dev/null || echo .)
jj_root=$(jj root --ignore-working-copy 2>/dev/null || echo .)
for envfile in ./.env "$git_root/.env" "$jj_root/.env"; do [ -f "$envfile" ] && grep -Eq '^[[:space:]]*(export[[:space:]]+)?(LINEAR_API_KEY|LINEAR_WORKSPACE)[[:space:]]*=' "$envfile" && { echo "refuse: $envfile defines LINEAR_API_KEY/LINEAR_WORKSPACE; linear-cli reads it into its own process" >&2; exit 1; }; done
```

## Checklist before any mutation

Assert `LINEAR_API_KEY` and `LINEAR_WORKSPACE` are unset (the pre-gate assertion above); refuse to proceed if `LINEAR_API_KEY` is present.
Run `linear auth whoami --workspace <slug>` and confirm the reported workspace is the intended personal-versus-work workspace.
Pass the workspace-selecting `--workspace <slug>` on every read or mutation; at 4.0.0 it is a global option on every command, `label list` included, whose workspace-labels filter is `--workspace-only` (verified in its help).
Never reach for `LINEAR_WORKSPACE` and never run a mutating `linear auth` subcommand.
