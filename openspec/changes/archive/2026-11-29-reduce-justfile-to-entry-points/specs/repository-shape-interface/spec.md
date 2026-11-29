## ADDED Requirements

### Requirement: Recipe bodies are entry points

`checks.x86_64-linux.justfile-entry-points` SHALL read `just --dump --dump-format json` over the tracked `justfile` and `justfiles/*.just` and fail, naming the module path, on a recipe that dumps `shebang: true`, has more than 3 body lines, or contains shell control, a `{{ if }}` expression or a command substitution other than the two allowed pins, unless it is excepted.

Trust boundary: the form of tracked recipe bodies as `just` 1.59.0 dumps them; not what a recipe does.

#### Scenario: A script is added as a recipe

- **WHEN** a change adds a recipe with a `#!/usr/bin/env bash` body, or two commands joined by `&&`, with no exception entry
- **THEN** `justfile-entry-points` fails and names the recipe's module path and the violation

#### Scenario: Allowed forms pass

- **WHEN** a recipe is one `nix run` of a flake app with `"$@"`, a `[working-directory]` and one dev-shell command, an `[env]` and one command, only dependencies, or `@just --list <module>`
- **THEN** `justfile-entry-points` does not report it

### Requirement: The entry-point exception list only shrinks by itself

Each exception entry SHALL name a recipe's module path and the sha256 of its dumped body, and `justfile-entry-points` SHALL fail when an entry's recipe no longer violates, when its body hash differs, or when it names no recipe. The check SHALL carry a `testSizes.checks` entry.

Trust boundary: stale and drifted entries; adding an entry is a reviewable diff, not a failure.

#### Scenario: A family migrates and its exception stays

- **WHEN** an excepted recipe is reduced to one line that runs a flake app, and its exception entry is not removed
- **THEN** the check fails, naming the entry as no longer needed

#### Scenario: An excepted script grows

- **WHEN** a change edits the body of an excepted recipe without updating its entry's hash
- **THEN** the check fails, naming the recipe and both hashes

### Requirement: The entry-point check proves its judge

`justfile-entry-points` SHALL judge a committed fixture justfile holding one recipe of each violation kind and one of each allowed form, and SHALL fail unless it reports each violating recipe and none of the allowed ones.

Trust boundary: the violation kinds the fixture holds.

#### Scenario: The judge is mutated

- **WHEN** the check's pattern for one violation kind is removed
- **THEN** the fixture's recipe of that kind is no longer reported and the check fails

### Requirement: Recipe logic is a package that declares its commands

Logic removed from a recipe SHALL live in `pkgs/by-name/<name>/` as a `writeShellApplication` whose `runtimeInputs` hold every command it runs, or as a `writers.writePython3Bin`, reached from the recipe as a flake app or package.

Trust boundary: where the logic lives and that its package builds, with shellcheck or flake8 at build; not its behaviour.

#### Scenario: A migrated recipe is read

- **WHEN** a recipe whose inline script was migrated is read with `just --show`
- **THEN** its body is one `nix run` of a flake app whose program is a `pkgs/by-name` package, and building that package runs shellcheck or flake8 over its source

### Requirement: Recipes that act beyond the working tree run main's tool

A recipe whose package acts on a forge, a remote host, a secret file or the shared jj state, or judges the change under review, SHALL run it as `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>`; a recipe whose subject is the working copy's own outputs SHALL run `.#<app>`.

Trust boundary: the revision named in the recipe; whether a recipe falls in the first class is judged in review.

#### Scenario: A recipe publishes or deploys

- **WHEN** a recipe runs a package that pushes to a forge, deploys a host or writes a secret file
- **THEN** the recipe names `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>`, so a change in the working copy does not alter the tool that acts on it

### Requirement: Packages that drive clan act on a throwaway clone

A recipe package that runs clan, or any tool that writes into the flake it is given, SHALL pass it a `git clone --shared` of the repository checked out at `origin/main` in a temporary directory removed on exit, SHALL set `CLAN_NO_COMMIT=1`, and SHALL warn when the clone's status is non-empty afterwards.

Trust boundary: the flake reference the package passes; not what clan writes inside the clone.

#### Scenario: A vars generator runs during an update

- **WHEN** `clan-update-ask` updates a host and clan runs a vars generator or an inventory migration
- **THEN** the shared working copy's status is unchanged, and the tool prints the clone's changed paths as a warning

### Requirement: Commands run on another host declare a fallback

A recipe package that runs a command on another host over ssh SHALL test for it there and either run a declared fallback or fail naming the missing command, since `runtimeInputs` do not reach the target.

Trust boundary: the commands the package runs remotely; not the target's PATH.

#### Scenario: The target lacks dix

- **WHEN** `clan-update-ask` diffs a new system on a host whose PATH has no `dix`
- **THEN** it says so and prints `nix store diff-closures` of the running and new systems instead

### Requirement: Error-prone recipe packages have a check

A recipe package whose behaviour can go wrong in argument mapping, parsing, or the handling of a secret SHALL have a check under `modules/checks/` that runs it against fixtures or stubs, with a negative control and a `testSizes.checks` entry.

Trust boundary: the behaviour the fixtures and stubs exercise.

#### Scenario: A secret reaches argv

- **WHEN** the package that provisions a bridge key is changed to pass the derived key to `sops` as an argument
- **THEN** its check, run with stub `bw` and `sops`, fails

### Requirement: The justfile is a root of entry points and namespaced modules

The root `justfile` SHALL hold entry points, a module table and `import 'justfiles/common.just'`; every other recipe SHALL be in a module `mod <name> 'justfiles/<name>.just'` that sets `working-directory` to the repository root, imports `common.just` and has a private default listing the module.

Trust boundary: the layout of the tracked justfile tree; which recipes stay at the root is judged in review.

#### Scenario: A module is listed

- **WHEN** `just docs` runs in the repository
- **THEN** it lists the `docs` module's recipes, and `just docs build` builds the documentation site from the repository root

### Requirement: The justfile layout is checked

`justfile-entry-points` SHALL fail on a module whose dumped `working_directory` setting is not `..`, and on an `import?` or `mod?` statement in the tracked justfile tree.

Trust boundary: the tracked justfile tree; a user's global justfile is outside it.

#### Scenario: A local justfile is imported

- **WHEN** a change adds `import? "justfile.local"` to the root justfile
- **THEN** `justfile-entry-points` fails, naming the statement

### Requirement: Every named recipe exists

`checks.x86_64-linux.justfile-references` SHALL extract each `just <name>` and `just <module> <name>` written as a command in `packages/docs`, the READMEs, `modules/`, `pkgs/`, `.github/` and `openspec/specs`, and fail, naming file and line, when one names no recipe, module or alias.

Trust boundary: tracked text at the checked commit, excluding `.github/deprecated/`, `openspec/changes/` and `docs/notes/`; not text hosts receive at activation.

#### Scenario: A recipe is renamed without its references

- **WHEN** a change renames a recipe and leaves a skill that still tells agents to run the old name
- **THEN** `justfile-references` fails, naming the skill's file and line

#### Scenario: Prose is not a reference

- **WHEN** a document says "just one server" in prose, and writes `just <name>` in backticks with a name that is no recipe, module or alias
- **THEN** the check passes the prose and fails on the backticked reference, naming its file and line: a reference is `just` after a backtick, line start, `$ `, `-c `, `run:`, `&&`, `;`, `(` or a quote, read in Markdown only in code spans and fenced code blocks, and elsewhere outside `#` comments except their code spans

#### Scenario: The reference judge is mutated

- **WHEN** the check judges its fixture with one dangling reference and one valid reference of each form
- **THEN** it reports exactly the dangling one, and fails if it reports any other or none

### Requirement: Reference allowances cover examples only

`justfile-references` SHALL excuse a name in a file only through an allowance entry naming the file, the name and a reason, for a generic example in a fleet-wide skill or an illustrative example in a decision record, and SHALL fail on an entry whose file no longer names it.

Trust boundary: the entries in the check module; whether an entry is an example of those two kinds is judged in review.

#### Scenario: An example leaves its skill

- **WHEN** a fleet-wide skill's generic example `just <name>` is removed and its allowance entry for that name stays
- **THEN** `justfile-references` fails, naming the entry as no longer needed

### Requirement: No package runs a recipe

`justfile-references` SHALL fail when a package under `pkgs/by-name/` or a flake app under `modules/apps/` lists `pkgs.just` as a runtime input, unless its exception list names that package for reading the justfile without running a recipe, and SHALL fail on an entry whose package no longer lists `pkgs.just`. The check SHALL carry a `testSizes.checks` entry.

Trust boundary: declared runtime inputs, not an inherited PATH; whether an excepted package runs no recipe is judged in review.

#### Scenario: An app calls a recipe

- **WHEN** a flake app's package lists `pkgs.just` in its runtime inputs to run a recipe
- **THEN** `justfile-references` fails, naming the package

#### Scenario: The recipe reference generator reads the justfile

- **WHEN** `pkgs/by-name/justfile-reference` lists `pkgs.just` to run `just --dump`, and the exception list names it
- **THEN** `justfile-references` does not report it

#### Scenario: An excepted package drops just

- **WHEN** the package named in the exception list stops listing `pkgs.just`
- **THEN** `justfile-references` fails, naming the entry as no longer needed
