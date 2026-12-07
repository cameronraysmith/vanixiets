## Why

Every Antigravity conversation starts in a fresh environment whose setup step spends about 97 s before it downloads a byte: about 65 s fetching the flake and its inputs cold, so that `nix run` can start `sandbox-setup`, and about 32 s evaluating the profile's home for `main`'s newest commits.
CI has already evaluated and built every one of those artifacts and published them to `cache.scientistexperience.net`, so the environment repeats work whose result already exists.
After setup, the repository's development environment is not ready either: measured in a fresh environment, the person's first `direnv allow` costs about 360 s in all, of which about 230 s is nix-direnv fetching 43 flake inputs the dev shell never uses, one GitHub tarball at a time, 62 s is a cold evaluation and 57.5 s is 925 MB of build inputs.
The person steering this work asked for both to be solved together, with the dev shell given the same care as the home: the most performant download and no repetition of evaluation CI already did, done right the first time.

The signed pointer is shelved (design D15).
The dev shell warm-up was delivered without it and accepted in a fresh conversation, and with the warm-up in place the pointer no longer improves the person's entry into the dev shell.
What it would still save, setup's selection phase at the start of each conversation and about half the background work, does not pay for a signing key, an effect, a branch, a ruleset pair and a second route by which sandboxes are told what to run.
The checks and the pointer program that have landed are inert, and the sections below describe the whole plan, kept so it can be resumed.

## What Changes

**CI publishes a manifest of what it built, and a pointer to it**
- From: nothing records which store paths CI built for a `main` commit; an environment learns them only by evaluating.
- To: a per-system manifest, a small text file built by CI from the flake (`checks.<system>.sandbox-manifest`), names each sandbox setup app, each sandbox profile's home, each dev shell's build inputs and the flake's input sources; an effect on every push to `main` checks that the caches serve every path the manifest names and their closures, and only then appends a commit to the branch `sandbox-pointer` whose one file names the `main` commit and the manifest's store path.
- Reason: the environment then reads two small files instead of evaluating; the manifest's content is CI's output under the cache signature, and which manifest is current rests on the branch's writer alone (design, D6).
- Impact: non-breaking; the writer is the existing GitHub App `vanixiets-flake-updater` and its token minting, with a ruleset pair of the branch's own that only the App may get past.

**The install step starts from the pointer**
- From: `scripts/sandbox-bootstrap.sh` runs `nix run git+https://…?ref=main&shallow=1#sandbox-setup`, which fetches the flake and its inputs before the app starts.
- To: the script fetches the branch `sandbox-pointer` at depth 1 with the image's `git`, verifies the commit's SSH signature against the public keys in `scripts/sandbox-pointer-signers` with the image's `ssh-keygen`, realises the manifest and the setup app substitute-only, and executes the app with the pointer; on a missing, unsigned, wrongly signed or malformed pointer, a path of the wrong name form, a failed realise, or an image without `git` or `ssh-keygen`, it prints one line and runs today's command.
- Reason: the app's own closure (129 paths, 129 MiB by narinfo) replaces a 65 s cold flake fetch, and the signature means only the effect's own key, not the App's, decides what an install step runs.

**The setup app accepts a pointer before it walks**
- From: `sandbox-setup` evaluates the home for `main`'s 5 newest commits and takes the first the cache serves.
- To: given a pointer whose commit is among `main`'s newest first-parent commits, it takes the selected profile's home from the manifest, realises and activates it; otherwise it walks as today.
  `claude-sandbox-setup` and the Claude Code setup box keep the walk, so it stays in daily use.

**The dev shell is fetched and evaluated in the background after activation**
- From: nothing prepares the dev shell.
- To: for a profile that names dev shells, setup realises, after activation and in the background, the dev shell's `inputDerivation` and the flake's input sources, each held by a GC root, and then evaluates the clone's dev shell once, so the person's first `direnv allow` finds the environment built, Nix's evaluation cache filled and nothing left to fetch. Whether that evaluation also runs the dev shell's hook, composing `AGENTS.md` for the agent, is open (design, D9).
- Reason: the input sources remove the largest part of the first entry's cost, nix-direnv's archive of every locked input, and the build inputs the download; fresh-environment runs confirmed that no input is then fetched. Without the evaluation the first entry measured 64.4 s; with it, 18.5 s. The person accepted that one evaluation of CI's work is repeated in each environment for that gain; the routes that would avoid it are rejected in the design (D7).
- Impact: `.envrc` is unchanged for every user and machine.

## Capabilities

### New Capabilities

- `sandbox-closure-pointer-interface` (interface): the manifest, the pointer branch and its writer, the install step's start from the pointer, the setup app's pointer mode and its fallbacks, and the dev shell prefetch with its GC roots.
  Trust boundary: it guarantees that an environment executes or activates only store paths of the expected name forms, substituted under the two cache keys, named by a manifest that nixbot built and that a pointer commit verified against the repository's signers file names, for a `main` commit within the window it states, and otherwise does what it did before this change. The cache signature shows only that nixbot built the manifest, for `main` or any pull request; the manifest is `main`'s because the effect running from `main` names it and signs the pointer with a key only its main trigger may declare, and only the App writes the branch. So choosing what an install step runs takes the pointer's signing key, which the effect holds, not the App's key, which `flake-update` and `pull-request-notes` also hold. It does not guarantee that the platform runs the install step, that the platform image has `git` and `ssh-keygen`, that the caches still serve the paths when the environment asks, that the platform keeps a background process alive, or that the checkout's dev shell matches the one the manifest names.
- `sandbox-development-environment` (behavioral): what a person's first entry into the repository's development environment costs after setup, and that the environment he enters is always that of his checkout.

### Modified Capabilities

- `world-assumptions` (world): the measured and source-read facts about Nix, nix-direnv, direnv and an Antigravity environment that the design depends on, and the designations the behavioral capability uses.

The interface `antigravity-sandbox-interface` of the change `bootstrap-antigravity-sandbox`, not yet archived, states the install step's `nix run` command (its R5); this change keeps that command as the fallback and adds the pointer path beside it in its own capability, and the two are reconciled when that change archives.

## Impact

- `modules/apps/sandbox-setup.{nix,sh}`, `sandbox-setup-select.sh`: the pointer mode, the profile table's dev shell list, the background prefetch and its marker.
- `scripts/sandbox-bootstrap.sh`: the pointer fetch and the start from it; the `claude-sandbox-setup-script` check gains the new rows.
- New checks on x86_64-linux: `sandbox-manifest` and `devshell-default-inputs`, with size classes; `flake-input-sources` is reused.
- `modules/effects/vanixiets/`: a `sandbox-pointer` effect on `main`, its program, its rehearsal check, and a package that shares `advance-deploy`'s git steps.
- GitHub settings: a ruleset pair for `refs/heads/sandbox-pointer`, one allowing only the App to create or update it and one forbidding force-pushes and deletion, and their read-back in the break-glass runbook (`packages/docs/src/content/docs/development/operations/break-glass-recovery.md`).
- `modules/home/users/{antigravity,claude-sandbox}/README.md`.
