# repository-shape-interface Specification

## Purpose

This capability (stratum: `interface`) states the host lists derived from the registry and the hand-written ones checked against it with controls; the host-onboarding guide's generated steps and their checks; the Hetzner boot loader that follows the server type; `just nix composition` and the `compositionRoutes` obligation over each configuration's `graph`; the priority and order mechanisms for package lists, Homebrew lists, review bindings, overlays and darwin activation snippets; the documented check placement rule and hand-entered secret shape; and the committed reader measure.
Trust boundary: the checks see names, definition sites, route kinds and evaluated values, not the contents of a list's rows, the provisioned server's firmware, unnamed modules or homes; profile contents are shown only by the built comparison; the measure is three runs per task of one model (A375, A376, A383, A384, A385, A386).

## Requirements

### Requirement: Each host list is derived from the registry or checked against it

Inventory `tags` and `description` SHALL be fields of `flake.fleet.hosts.<host>`; `flake.clan.inventory.machines`, `machineAnchors` in `checks/sops-correspondence.nix` and, where their values equal today's, the ssh `logins` SHALL be computed from the registry; the assert comparing `machineSystems` names with the inventory's SHALL be removed.

**Trust boundary**: where host facts are written; not that a fact is true of the machine.

#### Scenario: The derived lists are evaluated

- **WHEN** the inventory machines with their tags and descriptions, `machineAnchors` and the ssh `logins` are evaluated at the step's commit and at its parent
- **THEN** each value is equal, and none of their source files names a host literally outside comments

#### Scenario: A list left by design is read

- **WHEN** `ztRecords` and the `uncached-machine` subcommand of `pkgs/by-name/vanixiets-check`, which the nix module's `uncached-machine` recipe runs, are read
- **THEN** `ztRecords` is unchanged and named in the onboarding guide as the one list a new host joins by hand, and the subcommand reads the host's class from `lib.hosts` with no host list

### Requirement: Hand-written host lists are checked against the registry, with controls

Fleet checks SHALL fail, naming the host, when `lib/cloud-machines.nix`'s keys differ from the registry's cloud hosts or `observabilityHostsFor`'s keys from the registry's hosts; `structure-fleet` SHALL build its pin over the fleet and over mutants of it, and fail unless the pin fails on each mutant. The machine `testSizes` entries and `.sops.yaml` stay judged as today.

**Trust boundary**: agreement of names; not the rows' contents.

#### Scenario: A cloud row names no host

- **WHEN** a throwaway tree adds a row to `lib/cloud-machines.nix` for a name the registry lacks
- **THEN** the check fails naming that name

#### Scenario: The fleet pin's control is read

- **WHEN** `checks.x86_64-linux.structure-fleet` is built
- **THEN** it builds the fleet pin over the fleet, where it passes, and over two mutants of it, one machine dropped and that machine's class flipped, and it fails unless the pin's build fails on each mutant

### Requirement: The host-onboarding guide lists every generated step with the check that enforces it

One section of the host-onboarding guide SHALL list, in order, the steps a new host needs that no registry field can derive: machine key and vars, bridge files re-encrypted for the new recipient, and regenerated topology files; each SHALL name the check that fails until it is done.
The section SHALL also say that a deploy target's machine key gets no `fleet-deployers` link, and name the check that fails on one.

**Trust boundary**: the list and its checks; not the key material itself.

#### Scenario: A new enabled host's machine key names the deployer group

- **WHEN** a throwaway tree adds an enabled host whose machine key has a `groups/fleet-deployers` link
- **THEN** `sops-correspondence` fails naming that link, and the guide's section says the link is not made and names that check

### Requirement: A new Hetzner host's boot loader follows its server type

`nixos.hetzner-cloud` SHALL set UEFI with systemd-boot for `ccx*` and `cax*` server types and leave BIOS with GRUB for `cx*`; `flake.fleet.hosts.<host>.cloud.type` SHALL fail evaluation naming the host when its row has no type; a fleet obligation SHALL fail when a Hetzner host's boot loader differs from its type's.

**Trust boundary**: the configured loader; not the firmware of the provisioned server.

#### Scenario: A host forces the other loader

- **WHEN** a throwaway tree makes electrum force GRUB on
- **THEN** the machine check fails naming electrum and its server type

#### Scenario: electrum's hand-written lines are removed

- **WHEN** electrum's three boot-loader lines are removed after the mapping lands
- **THEN** electrum's toplevel drvPath equals the parent's, or the lines stay

### Requirement: A command prints any configuration's composition from its import tree

`just nix composition <name>` SHALL print, for a NixOS or darwin host or a standalone home, each named module in its evaluated `graph` with its route kind and parent file, and for a standalone home the systems it is built for. Integrated homes are printed as the standalone home plus the attachment's extra imports. This relies on A375, A383, A385 and A386.

**Trust boundary**: what the fleet description composes at a commit.

#### Scenario: magnetite's composition is printed

- **WHEN** `just nix composition magnetite` runs at a commit
- **THEN** it prints every named module of the graded enumeration key for magnetite, each with its route kinds: a name reached by several routes is printed once with all of them

#### Scenario: A home's systems are printed

- **WHEN** `just nix composition crs58` runs
- **THEN** it prints the systems for which `homeConfigurations` holds a `crs58` entry, equal to those `structure-home-configurations` pins

### Requirement: A named module arriving by an unknown route kind fails the machine check

The fleet obligation `compositionRoutes` SHALL fail, naming the host, the module and its parent's file, when a named module in any NixOS or darwin host configuration's `graph` has a route kind outside the entry point's list; the machine checks SHALL pass each configuration's `graph` to judges that ask for it. This relies on A383 and A386.

#### Scenario: A module reaches a host under an unknown parent

- **WHEN** the judge's fixture check gives it a graph with a named module under an unclassified parent
- **THEN** the judge returns one failure naming the module and the parent's file

#### Scenario: What the obligation does not judge

- **WHEN** an unnamed module or a home, integrated or standalone, is composed, or a named module is imported below another named module in any alias form
- **THEN** the obligation does not judge the unnamed module or the home, and the module below another named module has route kind `include`

#### Scenario: Its cost is measured first

- **WHEN** the obligation is registered
- **THEN** a `just nix eval-cost` run of one host's machine check with and without it is recorded beside its registration

### Requirement: Equal-priority collisions in the system path are settled by priority before order is sorted

For every enabled host, each path that two equal-priority members of the system path provide with differing contents SHALL have today's winner fixed by `lib.hiPrio` or `lib.lowPrio`, in a step before the sort. This relies on A376.

**Trust boundary**: the measured collisions; not packages added later.

#### Scenario: The collisions are listed

- **WHEN** the system path of each enabled host is built at the step's parent and its members' files compared
- **THEN** every path provided by two equal-priority members with differing contents is listed, and each has a priority mark at the step's commit

### Requirement: Package list order is irrelevant in every host and home

`environment.systemPackages` (NixOS, darwin), `home.packages` and nix-darwin's `homebrew.taps`, `homebrew.brews` and `homebrew.casks` SHALL each be re-declared once with only `apply = lib.sort`; the gh-dash `keybindings.prs` SHALL be attributes keyed by key; the nixpkgs overlays SHALL apply in one named list. This relies on A376 and A384.

**Trust boundary**: list order in evaluation; profile contents by the built comparison only.

#### Scenario: The sorted lists' keys are read

- **WHEN** the re-declarations of `environment.systemPackages`, `home.packages`, `homebrew.taps`, `homebrew.brews` and `homebrew.casks` are read
- **THEN** each holds only `apply = lib.sort`, the package lists comparing the name alone (`lib.getName` of a derivation, else its string), so same-named entries keep their definition order, and the Homebrew lists comparing `name`

#### Scenario: The home sort reaches every home

- **WHEN** the integrated homes' `home-manager.sharedModules` and `flake.lib.mkHome` are read
- **THEN** both include the module that sorts `home.packages`

#### Scenario: A darwin part moves in its list

- **WHEN** `base-homebrew`, or a module adding a cask, takes another position in the darwin base list or the import tree
- **THEN** every darwin toplevel's drvPath is unchanged, the `Brewfile` included

#### Scenario: The sort changes a file's content

- **WHEN** a system path built at the order step's commit resolves a path to a file whose content differs from its parent's
- **THEN** the step is not accepted; identical content from a different package is not a difference

### Requirement: Ordered-on-purpose lists take their order from one table

Every darwin `postActivation` and launchd activation snippet written in the fleet description SHALL take its `lib.mkOrder` priority from `activationOrder` in `modules/system/deploy-record.nix`, and `modules/README.md` SHALL name that table and the overlay list as the places order is written.

**Trust boundary**: the priorities written; not the upstream snippets' own priorities.

#### Scenario: A snippet has no slot

- **WHEN** the fleet description's darwin activation snippets are read
- **THEN** each uses a priority from `activationOrder`, including stibnite's k8s certificate snippet

### Requirement: One check placement rule is documented

`modules/README.md`, `modules/checks/README.md` and the checks skill SHALL state one rule: a value fact about one configuration is an assertion or fleet obligation, judged by the machine check every NixOS and darwin host has; a fact that spans configurations or concerns flake structure is a `modules/checks/` check with `testSizes` and a negative control; runtime behaviour is a runtime test.

**Trust boundary**: the documents agree; not that every existing check follows the rule.

#### Scenario: The documents are compared

- **WHEN** the three documents' placement rules for checks are read side by side
- **THEN** they state the same three rungs in the same order, and none names a host that has no machine check

### Requirement: One shape for a hand-entered secret is documented

The header of `modules/system/secrets.nix` and `modules/README.md` SHALL name one shape for a new hand-entered secret: a hidden prompt, `files.<f>.deploy = false`, and a script rendering the file the service reads; they SHALL name the script that exits 1 as superseded.

**Trust boundary**: the documented shape; not the generators already committed.

#### Scenario: A reader looks for how to declare a hand-entered token

- **WHEN** `modules/system/secrets.nix`'s header and the README's placement table are read
- **THEN** both name the same shape and cite an existing module that uses it

### Requirement: The reader measure is committed and its targets are per-run passes

`docs/notes/development/reader-measure/` SHALL hold the lookup questions and hard tasks with keys, the protocol with its tree and commands arms, and a grading script reporting each target as a count of runs meeting it, never as a rate.

**Trust boundary**: three runs per task and one model; not every reader.

#### Scenario: The re-measure is graded

- **WHEN** the grading script reads the re-measure's transcripts
- **THEN** it reports, per target, how many runs met it, beside the baseline, and the sample size

### Requirement: Recipe bodies are entry points

`checks.x86_64-linux.justfile-entry-points` SHALL read `just --dump --dump-format json` over the tracked `justfile` and `justfiles/*.just` and fail, naming the module path, on a recipe that dumps `shebang: true`, has more than 3 body lines, or contains shell control, a `{{ if }}` expression or a command substitution other than the two allowed pins, unless it is excepted.

**Trust boundary**: the form of tracked recipe bodies as `just` 1.59.0 dumps them; not what a recipe does.

#### Scenario: A script is added as a recipe

- **WHEN** a change adds a recipe with a `#!/usr/bin/env bash` body, or two commands joined by `&&`, with no exception entry
- **THEN** `justfile-entry-points` fails and names the recipe's module path and the violation

#### Scenario: Allowed forms pass

- **WHEN** a recipe is one `nix run` of a flake app with `"$@"`, a `[working-directory]` and one dev-shell command, an `[env]` and one command, only dependencies, or `@just --list <module>`
- **THEN** `justfile-entry-points` does not report it

### Requirement: The entry-point exception list only shrinks by itself

Each exception entry SHALL name a recipe's module path and the sha256 of its dumped body, and `justfile-entry-points` SHALL fail when an entry's recipe no longer violates, when its body hash differs, or when it names no recipe. The check SHALL carry a `testSizes.checks` entry.

**Trust boundary**: stale and drifted entries; adding an entry is a reviewable diff, not a failure.

#### Scenario: A family migrates and its exception stays

- **WHEN** an excepted recipe is reduced to one line that runs a flake app, and its exception entry is not removed
- **THEN** the check fails, naming the entry as no longer needed

#### Scenario: An excepted script grows

- **WHEN** a change edits the body of an excepted recipe without updating its entry's hash
- **THEN** the check fails, naming the recipe and both hashes

### Requirement: The entry-point check proves its judge

`justfile-entry-points` SHALL judge a committed fixture justfile holding one recipe of each violation kind and one of each allowed form, and SHALL fail unless it reports each violating recipe and none of the allowed ones.

**Trust boundary**: the violation kinds the fixture holds.

#### Scenario: The judge is mutated

- **WHEN** the check's pattern for one violation kind is removed
- **THEN** the fixture's recipe of that kind is no longer reported and the check fails

### Requirement: Recipe logic is a package that declares its commands

Logic removed from a recipe SHALL live in `pkgs/by-name/<name>/` as a `writeShellApplication` whose `runtimeInputs` hold every command it runs, or as a `writers.writePython3Bin`, reached from the recipe as a flake app or package.

**Trust boundary**: where the logic lives and that its package builds, with shellcheck or flake8 at build; not its behaviour.

#### Scenario: A migrated recipe is read

- **WHEN** a recipe whose inline script was migrated is read with `just --show`
- **THEN** its body is one `nix run` of a flake app whose program is a `pkgs/by-name` package, and building that package runs shellcheck or flake8 over its source

### Requirement: Recipes that act beyond the working tree run main's tool

A recipe whose package acts on a forge, a remote host, a secret file or the shared jj state, or judges the change under review, SHALL run it as `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>`; a recipe whose subject is the working copy's own outputs SHALL run `.#<app>`.

**Trust boundary**: the revision named in the recipe; whether a recipe falls in the first class is judged in review.

#### Scenario: A recipe publishes or deploys

- **WHEN** a recipe runs a package that pushes to a forge, deploys a host or writes a secret file
- **THEN** the recipe names `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>`, so a change in the working copy does not alter the tool that acts on it

### Requirement: Packages that drive clan act on a throwaway clone

A recipe package that runs clan, or any tool that writes into the flake it is given, SHALL pass it a `git clone --shared` of the repository.
The clone SHALL be checked out at origin's main, or for a deploy at the newest signed release, as fetched when the command runs.
It SHALL lie in a temporary directory removed on exit.
The package SHALL set `CLAN_NO_COMMIT=1`, and SHALL warn when the clone's status is non-empty afterwards.

**Trust boundary**: the flake reference the package passes; not what clan writes inside the clone.

#### Scenario: A vars generator runs during an update

- **WHEN** `clan-update-ask` updates a host and clan runs a vars generator or an inventory migration
- **THEN** the shared working copy's status is unchanged, and the tool prints the clone's changed paths as a warning

#### Scenario: The local origin/main is stale

- **WHEN** `just host update-ask <host>` runs in a repository whose `origin/main` is behind the newest signed release
- **THEN** clan updates the host from that release, and the repository's refs are unchanged

#### Scenario: Main is ahead of the release

- **WHEN** `just host update-ask <host>` runs and the source's main holds commits that no release contains
- **THEN** clan updates the host from the commit of main that the newest signed release names

#### Scenario: The newest commit on deploy is not a release

- **WHEN** `just host update-ask <host>` runs and the newest commit on `deploy` is unsigned, or signed by a key that is no release key
- **THEN** it names that commit and fails before any build or contact with the host

#### Scenario: The release cannot be fetched

- **WHEN** `just host update-ask <host>` runs and the fetch from origin fails
- **THEN** it says that nothing local is deployed instead, and fails before any build or contact with the host

### Requirement: Commands run on another host declare a fallback

A recipe package that runs a command on another host over ssh SHALL test for it there and either run a declared fallback or fail naming the missing command, since `runtimeInputs` do not reach the target.

**Trust boundary**: the commands the package runs remotely; not the target's PATH.

#### Scenario: The target lacks dix

- **WHEN** `clan-update-ask` diffs a new system on a host whose PATH has no `dix`
- **THEN** it says so and prints `nix store diff-closures` of the running and new systems instead

### Requirement: Error-prone recipe packages have a check

A recipe package whose behaviour can go wrong in argument mapping, parsing, or the handling of a secret SHALL have a check under `modules/checks/` that runs it against fixtures or stubs, with a negative control and a `testSizes.checks` entry.

**Trust boundary**: the behaviour the fixtures and stubs exercise.

#### Scenario: A secret reaches argv

- **WHEN** the package that provisions a bridge key is changed to pass the derived key to `sops` as an argument
- **THEN** its check, run with stub `bw` and `sops`, fails

### Requirement: The justfile is a root of entry points and namespaced modules

The root `justfile` SHALL hold entry points, a module table and `import 'justfiles/common.just'`; every other recipe SHALL be in a module `mod <name> 'justfiles/<name>.just'` that sets `working-directory` to the repository root, imports `common.just` and has a private default listing the module.

**Trust boundary**: the layout of the tracked justfile tree; which recipes stay at the root is judged in review.

#### Scenario: A module is listed

- **WHEN** `just docs` runs in the repository
- **THEN** it lists the `docs` module's recipes, and `just docs build` builds the documentation site from the repository root

### Requirement: The justfile layout is checked

`justfile-entry-points` SHALL fail on a module whose dumped `working_directory` setting is not `..`, and on an `import?` or `mod?` statement in the tracked justfile tree.

**Trust boundary**: the tracked justfile tree; a user's global justfile is outside it.

#### Scenario: A local justfile is imported

- **WHEN** a change adds `import? "justfile.local"` to the root justfile
- **THEN** `justfile-entry-points` fails, naming the statement

### Requirement: Every named recipe exists

`checks.x86_64-linux.justfile-references` SHALL extract each `just <name>` and `just <module> <name>` written as a command in `packages/docs`, the READMEs outside `openspec/changes/` and `docs/notes/`, `modules/`, `pkgs/`, `.github/` and `openspec/specs`, and fail, naming file and line, when one names no recipe, module or alias.

**Trust boundary**: tracked text at the checked commit; not text hosts receive at activation.

#### Scenario: A recipe is renamed without its references

- **WHEN** a change renames a recipe and leaves a skill that still tells agents to run the old name
- **THEN** `justfile-references` fails, naming the skill's file and line

#### Scenario: Prose is not a reference

- **WHEN** a document says "just one server" in prose, and writes `just <name>` in backticks with a name that is no recipe, module or alias
- **THEN** the check passes the prose and fails on the backticked reference, naming its file and line: a reference is `just` after a backtick, line start, `$ `, `-c `, `run:`, `&&`, `;`, `(` or a quote, read in Markdown only in code spans and fenced code blocks, and elsewhere outside `#` comments except their code spans

#### Scenario: The reference judge is mutated

- **WHEN** the check judges its fixture with one dangling reference and one valid reference of each form
- **THEN** it reports exactly the dangling one, and fails if it reports any other or none

### Requirement: Every named Makefile target exists

`checks.x86_64-linux.justfile-references` SHALL extract each `make` command written in the text the requirement `Every named recipe exists` scans, skipping flags and `VAR=value` assignments and not judging a command that names another Makefile with `-C`, `-f` or their long forms, and fail, naming file, line and target, when a target is no rule of the root `Makefile`.

**Trust boundary**: tracked text at the checked commit as that requirement reads it; not a command written after a quote, such as a single-quoted message, which is never read as a command, and not files outside the scan, such as the scripts under `scripts/`.

#### Scenario: A Makefile target is renamed without its references

- **WHEN** a change renames a target of the root `Makefile` and leaves a README that still tells a person to run the old name
- **THEN** `justfile-references` fails, naming the README's file and line and the old target

#### Scenario: The make judge is mutated

- **WHEN** the check judges its fixture, which names a missing target in a code span and in a fenced block, existing targets after a flag and an assignment, "make sure" in prose and in a quoted string, commands naming another Makefile with `-C` and `--file`, and the names of two assignments written without a space as targets
- **THEN** it reports exactly the missing targets and the assignment names, each with its file, line and target, and fails if it reports any other or none

### Requirement: Reference allowances cover examples only

`justfile-references` SHALL excuse a name in a file only through an allowance entry naming the file, the name and a reason, for a generic example in a fleet-wide skill or an illustrative example in a decision record, and SHALL fail on an entry whose file no longer names it.

**Trust boundary**: the entries in the check module; whether an entry is an example of those two kinds is judged in review.

#### Scenario: An example leaves its skill

- **WHEN** a fleet-wide skill's generic example `just <name>` is removed and its allowance entry for that name stays
- **THEN** `justfile-references` fails, naming the entry as no longer needed

### Requirement: No package runs a recipe

`justfile-references` SHALL fail when a package under `pkgs/by-name/` or a flake app under `modules/apps/` lists `pkgs.just` as a runtime input, unless its exception list names that package for reading the justfile without running a recipe, and SHALL fail on an entry whose package no longer lists `pkgs.just`. The check SHALL carry a `testSizes.checks` entry.

**Trust boundary**: declared runtime inputs, not an inherited PATH; whether an excepted package runs no recipe is judged in review.

#### Scenario: An app calls a recipe

- **WHEN** a flake app's package lists `pkgs.just` in its runtime inputs to run a recipe
- **THEN** `justfile-references` fails, naming the package

#### Scenario: The recipe reference generator reads the justfile

- **WHEN** `pkgs/by-name/justfile-reference` lists `pkgs.just` to run `just --dump`, and the exception list names it
- **THEN** `justfile-references` does not report it

#### Scenario: An excepted package drops just

- **WHEN** the package named in the exception list stops listing `pkgs.just`
- **THEN** `justfile-references` fails, naming the entry as no longer needed
