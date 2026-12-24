## ADDED Requirements

### Requirement: Each context surface declares a byte budget and a fragment selection

(R1) `flake.lib.agentContext.surfaces` SHALL hold one entry for each user-level context file `programs.agents-md` writes, except `~/.omp/agent/RULES.md`, whose text is made of marked lines and has its own limit, and for pi's `context`, each with `budget`, in bytes, and `fragments`, an ordered list naming `<package>/<fragment>` for fragments under the package's `.apm/instructions/`; a surface whose list omits `core/010-context-composition` SHALL begin with one line saying the file is generated.

**Discharged by**: `flake.lib.agentContext`; `programs.agents-md`, which composes each surface's text from its own list.

**Trust boundary**: it guarantees the size of the text each surface's file holds; it does not guarantee that a harness reads that file, how a harness counts or tokenizes it (A681), or that a harness's cap stays where A680, A683, A684 and A687 put it.

#### Scenario: A surface's list names a fragment

- **WHEN** a home configuration is activated
- **THEN** each surface's file holds the named fragments, frontmatter removed, in the listed order, and nothing else

### Requirement: A profile may replace a surface's selection, and the repository file has its own budget

(R1a) `flake.lib.agentContext.profiles.<profile>.<surface>` MAY replace a surface's `fragments` for one home profile, and `flake.lib.agentContext.repository.budget` SHALL hold the repository file's budget in bytes.

**Discharged by**: `flake.lib.agentContext`; `programs.agents-md`, which takes a profile's list when one exists.

#### Scenario: The antigravity home's `gemini` surface

- **WHEN** the `antigravity` home is activated
- **THEN** its `~/.gemini/GEMINI.md` holds the fragments of `flake.lib.agentContext.profiles.antigravity.gemini`, not those of the `gemini` surface's default list

### Requirement: A surface over its budget fails the check and warns at evaluation

(R2) When a surface's text, from its own list or a profile's, is longer in bytes than its budget, `agent-context-budgets` SHALL fail, and evaluating a home that has it SHALL warn and SHALL NOT fail; the warning SHALL name the surface, the length, the budget, and any harness whose known cap below that length cuts the text.

**Discharged by**: `agent-context-budgets`, which reads the same `surfaces` and `profiles` the homes do; the `warnings` of `programs.agents-md`.

**Commentary**: length only warns at evaluation because every deploy evaluates a home, and a text a few bytes long must not keep a host from being deployed.

#### Scenario: A fragment grows past a budget

- **WHEN** an edit makes the `gemini` surface's text 21,601 bytes long
- **THEN** `agent-context-budgets` fails, and evaluating a home prints a warning, both naming `gemini`, 21,601 and 21,600

### Requirement: A surface without a budget or a fragment fails evaluation

(R2a) Evaluating a home configuration SHALL fail when one of its surfaces lists a fragment that does not exist or has no budget, as SHALL `agent-context-budgets`.

**Discharged by**: the options of `programs.agents-md`; `agent-context-budgets`.

#### Scenario: A profile lists fragments for a surface that does not exist

- **WHEN** `flake.lib.agentContext.profiles.<profile>` names a surface that `surfaces` does not declare, and that therefore has no budget
- **THEN** `agent-context-budgets` fails, naming the profile and the surface, and evaluating a home of that profile fails

### Requirement: A split fragment's halves are its sentences unchanged

(R3) A fragment divided into a head and a tail SHALL become two fragments of the same package whose texts, after frontmatter, together hold the original's sentences unchanged and in their original order within each half, and every surface that lists the tail SHALL also list the head before it.

**Discharged by**: `agent-context-budgets`, which fails when a list names a tail without its head; review of the split as a move.

#### Scenario: A surface lists a tail alone

- **WHEN** a surface's list names `core/060-communication-tail` and not `core/060-communication-head`
- **THEN** `agent-context-budgets` fails, naming the surface and the missing head

### Requirement: The repository tier and every selection are held to their budgets from the sources

(R4) `checks.x86_64-linux.agent-context-budgets` SHALL fail when the projected size of the repository's composed `AGENTS.md`, the bytes of `agent-context-vanixiets`' fragments after frontmatter plus the composer's overhead, exceeds `flake.lib.agentContext.repository.budget`, or when any surface's or profile's selection exceeds its budget or names a missing file; it SHALL read only the fragment files, the root `apm.yml` and the selection data, and SHALL evaluate no host or home configuration.

**Discharged by**: `agent-context-budgets` in `modules/checks/`, declared in `testSizes.checks`.

#### Scenario: The repository tier grows past its budget

- **WHEN** a fragment of `agent-context-vanixiets` grows so that the projection exceeds 20,000 bytes
- **THEN** the check fails, and its log prints each fragment's bytes, the overhead, the projection and the budget

### Requirement: The overhead model matches the composer

(R5) The projection of R4 SHALL equal the byte count of the `AGENTS.md` that `just agents context` composes from the same fragments with the `apm` the dev shell provides.

**Discharged by**: a comparison at each change of the fragments' composer or of `apm`'s version, recorded in that change's description.

#### Scenario: apm changes its header

- **WHEN** an `apm` update changes the header, footer or source-comment lines it writes
- **THEN** the projection and the composed file's byte count differ, and the overhead model is corrected before the update lands

### Requirement: Sizes are reported from the sources

(R6) `just agents context-sizes` SHALL print, for each surface, each profile variant and the repository tier, each fragment's bytes after frontmatter, the total and the budget, evaluating only `flake.lib.agentContext` and reading only fragment files.

**Discharged by**: the `context-sizes` recipe in `justfiles/agents.just`.

#### Scenario: Someone needs the current inventory

- **WHEN** `just agents context-sizes` runs at any commit
- **THEN** it prints the table for that commit, and no document needs to hold a count of this content

### Requirement: The composer checks the size it wrote

(R7) `apm-context-compile` SHALL compare the byte count of the `AGENTS.md` it wrote with `flake.lib.agentContext.repository.budget` and, when the file is larger, SHALL print a warning naming both numbers and exit non-zero, leaving the file written.
A `--full` composition has no budget, and SHALL print its size.

**Discharged by**: `apm-context-compile`; the dev shell's hook, which reports a non-zero exit as a warning; `sandbox-setup`'s marker line.

#### Scenario: apm lengthens its header

- **WHEN** an `apm` update makes the composed file 20,050 bytes while the check's projection is 19,900
- **THEN** the next composition prints a warning naming 20,050 and 20,000, and the agent still has the file

### Requirement: omp takes the repository's text from CLAUDE.md

(R8) The repository SHALL hold an omp project configuration that disables the context file `context-file:project:AGENTS.md`, so that a top-level omp session in a checkout takes `CLAUDE.md`, and its subagents receive the same text.

**Discharged by**: `.omp/config.yml`.

**Relies on**: A740.

**Trust boundary**: it guarantees which file omp selects; it does not guarantee that `CLAUDE.md` exists, which the composer writes at dev shell entry.

#### Scenario: A subagent in a checkout

- **WHEN** a fresh omp session in a composed checkout starts a subagent
- **THEN** the subagent's prompt holds the repository's text, under the path of `CLAUDE.md`
