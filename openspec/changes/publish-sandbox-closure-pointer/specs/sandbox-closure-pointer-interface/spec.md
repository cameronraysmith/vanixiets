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

(R3) On each push to `main`, the `sandbox-pointer` effect SHALL take each manifest path from nixbot's record of its attached build (R3d, R3j, R3e), and SHALL commit a pointer for `--rev` only when `nix-store --realise --dry-run` of every manifest and every path it names, against a scratch store where none is valid, with the caches and keys of `lib/caches.nix` and `narinfo-cache-negative-ttl` 0, exits 0 and prints no block under `don't know how to build these paths`.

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

### Requirement: The effect reads the build it is attached to, checked against its tree

(R3d) The effect SHALL take the build named by the `build_id` claim of its workload id token, found among the three newest pages of nixbot's build list, and SHALL use it only when its `tree_hash` equals `--rev`'s tree, whatever its `commit_sha`, `branch` and `pr_number`; a build not found within those pages, or of another tree, SHALL leave the pointer unchanged and exit non-zero.

**Discharged by**: the effect's rehearsal check, against recorded responses and a fake token endpoint.

#### Scenario: A batch-merge tip whose record carries the pull request's head

- **WHEN** the attached build's `commit_sha` is the pull request's head and its `tree_hash` is `--rev`'s tree
- **THEN** the effect uses that build's manifest path

#### Scenario: The attached build holds another tree

- **WHEN** the attached build's `tree_hash` is not `--rev`'s tree
- **THEN** the effect leaves `sandbox-pointer` at its previous head and exits non-zero, naming both trees

#### Scenario: The attached build is beyond the bound

- **WHEN** no item of the three newest pages has the claim's `build_id`
- **THEN** the effect prints `sandbox-pointer: no matching record for <rev> (tree <tree>)`, a message no other failure prints, leaves `sandbox-pointer` at its previous head and exits non-zero

### Requirement: Without a token the effect searches by tree

(R3j) When the effect receives no id-token variables or its token request fails, it SHALL use the builds in the three newest pages whose `tree_hash` equals `--rev`'s tree and whose `status` is `succeeded`, whatever their commit, and SHALL use a manifest path only when they name exactly one distinct `outputs.out`; differing paths or none SHALL leave the pointer unchanged and exit non-zero.

**Discharged by**: the effect's rehearsal check, against recorded responses with the token endpoint absent.

#### Scenario: A cancelled record beside a succeeded one

- **WHEN** a tree has a cancelled batch record with no attributes and a succeeded record
- **THEN** the effect ignores the cancelled record and uses the succeeded one's manifest path

#### Scenario: A pull request's merge tree

- **WHEN** a pull-request record under `--rev` has a `tree_hash` that is the head merged with its base
- **THEN** the effect does not match it

#### Scenario: Two records name different paths

- **WHEN** two succeeded records of `--rev`'s tree name different manifest paths for one system
- **THEN** the effect leaves `sandbox-pointer` at its previous head and exits non-zero, naming both paths

#### Scenario: No record of the tree

- **WHEN** no succeeded record of `--rev`'s tree is listed
- **THEN** the effect prints `sandbox-pointer: no matching record for <rev> (tree <tree>)` and exits non-zero

### Requirement: The effect parses the build record exactly and fails closed

(R3e) In each record it uses, the effect SHALL require the build's `status` to be `succeeded` and SHALL take for each published system the one attribute whose `attr` names that system's `sandbox-manifest` and whose `system` is that system, using its `outputs.out` only when its `status` is `succeeded` or `skipped_local`; a missing field, a missing attribute, any other status, or two such attributes SHALL leave the pointer unchanged and exit non-zero.

**Discharged by**: the effect's rehearsal check, with recorded responses in which the attribute was built, skipped as already local, failed, and absent.

#### Scenario: The manifest was not rebuilt

- **WHEN** the attribute has `status` `skipped_local` and `cached` true, with `outputs.out` set
- **THEN** the effect uses that path

#### Scenario: The manifest's build failed

- **WHEN** the record's manifest attribute has `status` `failed`
- **THEN** the effect leaves `sandbox-pointer` at its previous head and exits non-zero, naming the status

### Requirement: The effect asks nixbot at the address nixbot gives it

(R3f) The effect SHALL reach nixbot's HTTP interface at `NIXBOT_API_URL` as nixbot sets it in the effect's environment, and SHALL fail closed when the variable is absent or the request fails.

**Discharged by**: the effect's program; its first run on `main`, which records the variable's value and shows the request reaches nixbot.

#### Scenario: The interface does not answer

- **WHEN** the request to `NIXBOT_API_URL` fails
- **THEN** the effect leaves `sandbox-pointer` at its previous head and exits non-zero

### Requirement: The effect never discloses its tokens

(R3i) The effect SHALL NOT print, log or write the id token or the task token it handles.

**Discharged by**: the effect's rehearsal check, which asserts that the program's output in every case contains neither token.

#### Scenario: A failed run

- **WHEN** the effect fails after obtaining an id token
- **THEN** its output names the failure and contains neither the id token nor the task token

### Requirement: The effect's program refers to no sandbox build output

(R3g) The derivation closure of the `sandbox-pointer` effect SHALL NOT contain the derivation of any `sandbox-manifest`, sandbox home, setup app, dev shell or `flake-input-sources`.

**Discharged by**: `checks.x86_64-linux.effects-interpreter`'s assertion over the live effect's derivation closure, and its mutant whose program embeds a manifest path.

#### Scenario: A program embeds the manifest

- **WHEN** the effect's program refers to a `sandbox-manifest` output with string context
- **THEN** `effects-interpreter` fails, naming the manifest's drvPath

### Requirement: The fields the effect reads exist in the pinned nixbot

(R3h) Every response field the effect reads SHALL appear in its recorded responses and as a field of the matching response model (`Build`, `BuildPage`, `BuildDetail`, `Attribute` in `nixbot/web/api_routes.py`) of the nixbot source the flake locks.

**Discharged by**: a check in `modules/checks/` reading the locked nixbot source and the recorded responses.

#### Scenario: A nixbot bump renames a field

- **WHEN** the locked nixbot's `Attribute` model no longer has a field the effect reads
- **THEN** the check fails, naming the field, before any effect on `main` runs with that nixbot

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

(R7) After activating from a pointer, `sandbox-setup` SHALL start one detached job and return without waiting for it; for each name in its profile's `devShells`, the job SHALL run `nix-store --realise --max-jobs 0` of the manifest's `devshell <name>` and `inputs` paths and then evaluate the clone's dev shell with the installable and flags `.envrc` passes, writing to `devshell.log`; a profile with no dev shells SHALL start none, and a setup that walked SHALL start only the warm-up of R7d.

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
Superseded: "recommended pending the person" is the state before the design's D14, where form 2 is recorded as adopted and delivered.

#### Scenario: After setup

- **WHEN** setup has finished in an Antigravity environment
- **THEN** no direnv layout exists for the checkout's directory, direnv reports its `.envrc` blocked, and every file setup's job changed in the clone or `.git` is one the dev shell's hook writes

### Requirement: The dev shell evaluation never fails setup

(R7c) The detached job SHALL run the dev shell evaluation once, bounded by a timeout of 300 s, and SHALL record its status and seconds in its marker line; its failure or timeout SHALL change nothing setup reported for the home.

**Discharged by**: `sandbox-setup.sh`; the `claude-sandbox-setup-script` check's rows for an evaluation that fails and one that times out.

#### Scenario: The evaluation times out

- **WHEN** the dev shell evaluation runs past 300 s
- **THEN** it is stopped, the marker records the timeout, the home stays activated, and the person's first entry evaluates as it would without the job

### Requirement: Without a pointer, setup warms the clone's dev shells

(R7d) When the install step names the clone in `SANDBOX_CLONE` and the selected profile's `devShells` is not empty, `sandbox-setup` SHALL, after its marker, start one job in a new session with stdin from `/dev/null` and return without waiting for it; in the clone, the job SHALL run `nix develop --accept-flake-config --no-write-lock-file .#<name> --command true` for each name, then `nix flake archive --accept-flake-config --no-write-lock-file`; otherwise setup SHALL start none.

**Relies on**: A673, A674.

**Discharged by**: `sandbox-setup-warm.sh` and `sandbox-setup.sh`; the `claude-sandbox-setup-script` check's rows `warm-no-clone`, `warm-no-shells` and `warm-detached`.

**Commentary**: delivered first, without the pointer (design D14): the job evaluates in the environment and fetches each input from its origin or from a cache the flake's configuration names. R7, R7a and R7c, the realise from the manifest, are paused pending the measurement of task 5.5; R7b holds for this job as written.

#### Scenario: An Antigravity setup with no pointer

- **WHEN** the install step runs `sandbox-setup` for `antigravity` from its checkout
- **THEN** setup returns before the job ends, the job's line reaches `warm-up.log`, and once it ends `AGENTS.md` exists in the clone and the person's first `direnv allow` fetches nothing

### Requirement: The warm-up is bounded and recorded, and never fails setup

(R7e) The warm-up job SHALL use the `nix` found first in the home's `.nix-profile/bin` and then in `/nix/var/nix/profiles/default/bin`, SHALL bound its evaluation by 600 s and its archive by 900 s, and SHALL append one line to `warm-up.log` in the log directory with each part's status and seconds; a part's failure or timeout, or a failure to start the job, SHALL change nothing setup reported for the home.

**Discharged by**: `sandbox-setup-warm.sh`; the `claude-sandbox-setup-script` check's rows `warm-detached`, `warm-failing`, `warm-timeout` and `warm-launch-fails`, and the mutants that must fail them.

#### Scenario: A part fails or times out

- **WHEN** the archive fails, or the evaluation runs past its timeout
- **THEN** the job's line records that part's status, 124 for the timeout, `setup.log`'s marker is unchanged, and the home stays activated

### Requirement: The repository's direnv file is unchanged

(R8) `.envrc` SHALL load the dev shell only through nix-direnv's `use flake`, with no branch that reads the pointer, the manifest or any file setup writes.

**Relies on**: A672.

#### Scenario: Another user's machine

- **WHEN** a person on a fleet host enters the repository
- **THEN** direnv runs the same `.envrc` as before this change
