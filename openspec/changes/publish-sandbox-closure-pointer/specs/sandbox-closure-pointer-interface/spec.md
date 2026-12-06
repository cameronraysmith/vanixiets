## ADDED Requirements

### Requirement: CI builds one manifest per gated system

(R1) For each system in `flake.lib.gatedSystems` that a sandbox profile runs on, `checks.<system>.sandbox-manifest` SHALL be a text file named `sandbox-manifest-<system>` whose closure is the file alone, because each store path it names is written with its string context discarded.

**Discharged by**: `sandbox-manifest` in `modules/checks/`.

#### Scenario: The manifest is fetched alone

- **WHEN** an environment realises a manifest's store path
- **THEN** only the manifest itself is downloaded

### Requirement: The manifest names every sandbox artifact of its system

(R1a) A manifest's lines SHALL be `format 1`, `system <system>`, `setup <app> <path>` for `sandbox-setup` and `claude-sandbox-setup`, `home <profile> <path>` for each entry of `flake.lib.sandboxSetupProfiles`, `devshell <name> <path>` naming `devShells.<system>.<name>.inputDerivation` for each dev shell a profile lists, and `inputs <path>` naming `checks.<system>.flake-input-sources`.

**Discharged by**: `sandbox-manifest`; the profile table's `devShells` lists.

#### Scenario: A profile is added

- **WHEN** an entry is added to `flake.lib.sandboxSetupProfiles`
- **THEN** the next manifest has a `home` line for it

### Requirement: The manifest is generated from check names

(R1b) `sandbox-manifest` SHALL take each path from a check of its system named in a literal list of check attribute names, so that every path it names is a check's output that nixbot builds and publishes, and the only assertion over that list SHALL compare names with the system's check key set, forcing no derivation.

**Discharged by**: `sandbox-manifest`'s definition; the names-only assertion.

#### Scenario: A listed check is renamed or removed

- **WHEN** a name in the list is not an attribute of `checks.<system>`
- **THEN** evaluation fails naming it, without forcing any check's derivation

### Requirement: The pointer is one file on its own branch

(R2) The branch `sandbox-pointer` SHALL hold one file, `pointer`, whose lines are `format 1`, `commit <40 hexadecimal digits>` and one `manifest <system> <path>` line per published system, and each of its commits SHALL carry the trailer `Main: <commit>` naming the same commit.

**Discharged by**: the `sandbox-pointer` effect and its rehearsal check.

#### Scenario: The branch is read

- **WHEN** the head of `sandbox-pointer` is read
- **THEN** its tree holds `pointer` alone, and its `Main:` trailer equals the file's `commit` line

### Requirement: Only the App moves the pointer, and only forward

(R2a) Only the GitHub App `vanixiets-flake-updater` SHALL create or update `sandbox-pointer`, and nobody SHALL force-push or delete it.

**Discharged by**: a ruleset pair of the branch's own: one with `creation` and `update` whose only bypass actor is the App, "always", and one with `deletion` and `non_fast_forward` with no bypass actor; their ids are recorded here once created.

#### Scenario: A person pushes to the branch

- **WHEN** an account other than the App pushes to `sandbox-pointer`
- **THEN** GitHub refuses the push

#### Scenario: The rulesets are read back

- **WHEN** `gh api repos/cameronraysmith/vanixiets/rules/branches/sandbox-pointer` is read
- **THEN** it lists `creation` and `update` from the first ruleset of the pair and `deletion` and `non_fast_forward` from the second, and no rule of the deploy pair

### Requirement: The effect writes a pointer only when the caches serve everything it names

(R3) On each push to `main`, the `sandbox-pointer` effect SHALL take each manifest path from its own program without evaluating the flake, and SHALL commit a pointer for `--rev` only when `nix-store --realise --dry-run` of every manifest and every path it names, against a scratch store in which none is valid, with the two caches and keys of `lib/caches.nix` and `narinfo-cache-negative-ttl` 0, exits 0 and prints no block under `don't know how to build these paths`.

**Relies on**: A184.

**Discharged by**: the effect's rehearsal check, which runs the real `nix-store` against a `file://` fake cache.

#### Scenario: A top-level path is not served

- **WHEN** the effect runs and a manifest path's own narinfo is absent from the caches
- **THEN** the dry run still exits 0, the effect reads the path under `don't know how to build these paths`, prints it, leaves `sandbox-pointer` at its previous head and exits non-zero

#### Scenario: A deep reference is not served

- **WHEN** every manifest path's narinfo is served but one path deep in a closure is not
- **THEN** the effect prints that path, leaves `sandbox-pointer` at its previous head and exits non-zero

#### Scenario: The manifest is unchanged

- **WHEN** the effect runs for a commit whose manifest paths equal those of the current pointer
- **THEN** it still commits a pointer naming the new commit

### Requirement: The effect moves the pointer only to a newer main commit

(R3a) The effect SHALL refuse a `--rev` that is not on `main`, SHALL exit 0 without a commit when the branch's `Main:` commit is `--rev` or descends from it, and SHALL push without force, with the current head as the new commit's parent.

**Discharged by**: the effect's rehearsal check.

#### Scenario: A newer commit was written first

- **WHEN** the effect runs for a commit that the branch's `Main:` commit descends from
- **THEN** it prints that the pointer is newer, pushes nothing and exits 0

### Requirement: The effect signs each pointer commit and verifies its own signature

(R3b) The effect SHALL sign each pointer commit with `SANDBOX_POINTER_SIGNING_KEY` as an SSH signature in namespace `git`, and SHALL push it only after `git verify-commit` accepts it against `scripts/sandbox-pointer-signers` as committed on `main`.

**Discharged by**: the effect's rehearsal check.

#### Scenario: The secret is not the committed signer

- **WHEN** `SANDBOX_POINTER_SIGNING_KEY` holds a key whose public half is not in `scripts/sandbox-pointer-signers`
- **THEN** the effect pushes nothing and exits non-zero, naming the failed verification

### Requirement: Only the pointer effect's main trigger may hold its signing key

(R3c) Evaluation of every herculesCI output SHALL fail when an effect other than `sandbox-pointer`, or a trigger of it other than `main`, declares `SANDBOX_POINTER_SIGNING_KEY`, naming the entry, as it does for `DEPLOY_SIGNING_KEY` and `advance-deploy`.

**Discharged by**: the signing-secret table in `modules/effects/vanixiets/registry.nix`; `checks.x86_64-linux.effects-interpreter`'s cases.

#### Scenario: Another effect names the key

- **WHEN** an effect other than `sandbox-pointer` lists `SANDBOX_POINTER_SIGNING_KEY` among a trigger's secrets
- **THEN** evaluation fails, naming that effect

### Requirement: The install step starts the setup app from the pointer

(R4) When `git` and `ssh-keygen` are on its PATH, `scripts/sandbox-bootstrap.sh` SHALL first fetch `refs/heads/sandbox-pointer` at depth 1, verify it (R4c), read `pointer`, realise the manifest for its system and the manifest's `setup sandbox-setup` path substitute-only from the two caches, and execute that path's `bin/sandbox-setup` with the pointer's text in `SANDBOX_POINTER` and the manifest's path in `SANDBOX_MANIFEST`.

**Relies on**: A175, A616, A622, A677.

**Discharged by**: the script; the `claude-sandbox-setup-script` check's rows, run with `PATH=/usr/bin:/bin`, for a valid pointer, a missing branch, a wrong name form, a failed realise, a pointer without the machine's system, and no `git` or `ssh-keygen`.

#### Scenario: A published pointer

- **WHEN** the install step runs and the pointer and its manifest are served
- **THEN** `install.log` shows the manifest and setup paths realised, and no flake fetched, before `sandbox-setup` starts

### Requirement: The install step uses only a pointer that verifies against the repository's signers

(R4c) The install step SHALL read the pointer's text only after `git verify-commit`, with `gpg.format=ssh`, `gpg.ssh.allowedSignersFile` set to `scripts/sandbox-pointer-signers` from its own checkout, a scratch `HOME` and `GIT_CONFIG_NOSYSTEM=1`, accepts the fetched commit.

**Discharged by**: the script; the `claude-sandbox-setup-script` check's rows for a pointer signed by a listed key, by either of two listed keys, by an unlisted key, and unsigned.

#### Scenario: A pointer signed by another key

- **WHEN** the fetched commit is signed by a key the signers file does not list
- **THEN** the script prints `sandbox-bootstrap: pointer unusable (signature); evaluating main` and runs `nix run` as before, never reading the pointer

#### Scenario: An unsigned pointer

- **WHEN** the fetched commit carries no signature
- **THEN** the script prints the same line and runs `nix run` as before

#### Scenario: Two keys during a rotation

- **WHEN** the signers file lists two keys and the commit is signed by either
- **THEN** the script accepts the pointer

### Requirement: The install step accepts only paths of the expected name form

(R4a) The install step SHALL use the manifest path only when it matches `^/nix/store/[0-9a-df-np-sv-z]{32}-sandbox-manifest-<system>$` and the setup path only when it matches `^/nix/store/[0-9a-df-np-sv-z]{32}-sandbox-setup$`.

**Discharged by**: the script; the `claude-sandbox-setup-script` check.

#### Scenario: A path of another name

- **WHEN** the pointer's `manifest` path for the system, or the manifest's setup path, does not match its name form
- **THEN** the install step treats the pointer as unusable

### Requirement: The install step falls back to evaluating main

(R4b) When `git` or `ssh-keygen` is missing, or fetching, verifying, checking, realising or executing from the pointer fails, the install step SHALL print one line `sandbox-bootstrap: pointer unusable (<step>); evaluating main` and run its `nix run` command unchanged, and SHALL never proceed on a pointer that did not verify.

**Discharged by**: the script; the `claude-sandbox-setup-script` check.

#### Scenario: No pointer branch

- **WHEN** `sandbox-pointer` does not exist
- **THEN** the script prints the fallback line naming the fetch and runs `nix run` as before

### Requirement: The setup app accepts only a current pointer

(R5) When `SANDBOX_POINTER` and `SANDBOX_MANIFEST` are set, `sandbox-setup` SHALL accept them only when the pointer's commit is among `main`'s 100 newest first-parent commits and the manifest has a `home` line for the selected profile whose path matches `^/nix/store/[0-9a-df-np-sv-z]{32}-home-manager-generation$`.

**Relies on**: A612.

**Discharged by**: `choose` in `modules/apps/sandbox-setup.sh`; the `claude-sandbox-setup-script` check's rows for a current pointer, a pointer outside the window, a manifest without the profile and a wrong name form.

#### Scenario: A pointer older than the window

- **WHEN** the pointer's commit is not among `main`'s 100 newest first-parent commits
- **THEN** `sandbox-setup` prints that the pointer is stale and walks `main`'s newest commits

#### Scenario: The remote refuses the commit-only clone

- **WHEN** the clone of `main`'s 100 newest commits with `--filter=tree:0` fails
- **THEN** `sandbox-setup` treats the pointer as stale, makes no unfiltered clone at depth 100, and walks with the unfiltered depth-5 clone

### Requirement: The setup app activates the manifest's home or walks

(R5a) Having accepted a pointer, `sandbox-setup` SHALL realise and activate the profile's home from the manifest as it activates a walked one and record `mode=pointer` with the pointer's commit in `setup.log`; when the realise fails, it SHALL print one line and walk.

**Discharged by**: `modules/apps/sandbox-setup.sh`; the `claude-sandbox-setup-script` check's row for a failed realise.

#### Scenario: A home built for another user

- **WHEN** the activation of the manifest's home starts with `USER` and `HOME` other than the ones it was built for
- **THEN** the activation's own check refuses, and `setup.log` records the activation's failure

### Requirement: The Claude Code setup keeps the walk

(R6) `claude-sandbox-setup` SHALL ignore `SANDBOX_POINTER` and `SANDBOX_MANIFEST`, and the Claude Code setup box SHALL stay the `nix run` bootstrap it is, so the walk runs in every Claude Code environment snapshot.

**Discharged by**: the `claude-sandbox-setup-script` check, which runs `claude-sandbox-setup` with both variables set to a current pointer and finds that it walks.

#### Scenario: A Claude Code snapshot is built

- **WHEN** a Claude Code environment snapshot runs its setup box
- **THEN** `setup.log` records `mode=tracked` or `mode=none`, never `mode=pointer`

### Requirement: Setup fetches the profile's dev shells after activation

(R7) After activating from a pointer, `sandbox-setup` SHALL start one detached job and return without waiting for it; for each name in its profile's `devShells`, the job SHALL run `nix-store --realise --max-jobs 0` of the manifest's `devshell <name>` and `inputs` paths and then evaluate the clone's dev shell with the installable and flags `.envrc` passes, writing to `devshell.log`; a profile with no dev shells, or a setup that walked, SHALL start none.

**Relies on**: A670, A673, A674.

**Discharged by**: `sandbox-setup.sh`; the `claude-sandbox-setup-script` check's rows for a profile with and without dev shells.

#### Scenario: An Antigravity setup from the pointer

- **WHEN** `sandbox-setup` activates `antigravity` from the pointer
- **THEN** it returns before the dev shell's realise ends, and once the job ends a `nix develop .#default --accept-flake-config --command true` in the clone takes a few seconds rather than a full evaluation

### Requirement: The dev shell fetch is rooted and recorded

(R7a) The dev shell's realise SHALL add an indirect GC root for each path it realises under `<log directory>/gcroots/`, and append one marker line to `setup.log` with its status, its seconds, the pointer's commit and the checkout's `HEAD`.

**Discharged by**: `sandbox-setup.sh`.

#### Scenario: The disk fills during the dev shell fetch

- **WHEN** the environment's disk fills before the dev shell's realise ends
- **THEN** the realise fails, `setup.log` gains its marker with a non-zero status, and the home activated before it stays valid and current

#### Scenario: The roots survive a collection

- **WHEN** `nix-store --gc` runs after the dev shell's realise ended
- **THEN** the dev shell's `inputDerivation` and the input sources stay valid, and `setup.log` holds the marker line

### Requirement: Setup writes into the checkout only through the dev shell's own hook, and does not approve it

(R7b) `sandbox-setup` SHALL write no file into the checkout or its `.git` itself, SHALL let anything be written there only by running the dev shell's own hook at most once, and SHALL NOT run `direnv allow`.

**Discharged by**: `sandbox-setup.sh`, which names no direnv command and no path in the checkout.

**Commentary**: with the evaluation in form 1 of the design's D9 nothing is written there; with form 2, recommended pending the person, the hook writes what a person's first entry would.

#### Scenario: After setup

- **WHEN** setup has finished in an Antigravity environment
- **THEN** no direnv layout exists for the checkout's directory, direnv reports its `.envrc` blocked, and every file setup's job changed in the clone or `.git` is one the dev shell's hook writes

### Requirement: The dev shell evaluation never fails setup

(R7c) The detached job SHALL run the dev shell evaluation once, bounded by a timeout of 300 s, and SHALL record its status and seconds in its marker line; its failure or timeout SHALL change nothing setup reported for the home.

**Discharged by**: `sandbox-setup.sh`; the `claude-sandbox-setup-script` check's rows for an evaluation that fails and one that times out.

#### Scenario: The evaluation times out

- **WHEN** the dev shell evaluation runs past 300 s
- **THEN** it is stopped, the marker records the timeout, the home stays activated, and the person's first entry evaluates as it would without the job

### Requirement: The repository's direnv file is unchanged

(R8) `.envrc` SHALL load the dev shell only through nix-direnv's `use flake`, with no branch that reads the pointer, the manifest or any file setup writes.

**Relies on**: A672.

#### Scenario: Another user's machine

- **WHEN** a person on a fleet host enters the repository
- **THEN** direnv runs the same `.envrc` as before this change
