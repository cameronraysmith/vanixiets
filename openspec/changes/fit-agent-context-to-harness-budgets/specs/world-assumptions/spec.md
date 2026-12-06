## ADDED Requirements

### Requirement: A680 — Antigravity cuts each rule file at 24,000 bytes

It is true of Antigravity, independent of what this fleet builds, that it truncates each rule file it loads, `AGENTS.md` and `GEMINI.md` in a repository and in `~/.gemini` among them, at 24,000 bytes after includes are expanded, and loads both names when both exist.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: documented in [Rules](https://antigravity.google/docs/rules/) and [Remote Agents](https://antigravity.google/docs/remote-agents#rules-and-skills), read on 2026-12-06; measured on 2026-12-06 in a remote conversation, whose `~/.gemini/GEMINI.md` of 37,790 bytes arrived ending `<truncated 13844 bytes>` and whose repository `AGENTS.md` of 52,757 bytes arrived ending `<truncated 28797 bytes>` (`logs/agy-devshell-measure-20261206-151605.md`, item F, which is git-ignored).

#### Scenario: The cap moves

- **WHEN** a conversation reports a rule file of at most 24,000 bytes as truncated, or one of more than 24,000 bytes whole
- **THEN** this assumption is void, and the `gemini` surface's and the repository file's budgets must be re-derived

### Requirement: A681 — Antigravity's always-on rules share a 20,000-token budget

It is assumed, documented but not observed, of Antigravity that all always-on rules together share a budget of 20,000 tokens, and that past it the largest files are replaced by their path and a description.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: documented in [Rules](https://antigravity.google/docs/rules/), read on 2026-12-06; the tokenizer the budget counts with is not documented.

#### Scenario: A file under its byte cap is demoted

- **WHEN** a conversation whose rule files total less than this change's estimate of 20,000 tokens shows one of them as a path and description
- **THEN** this assumption is void, and the budgets must be re-derived from the platform's own count

### Requirement: A682 — Antigravity reads rule files after the install step and on every turn

It is assumed of an Antigravity remote environment that the platform assembles a conversation's first context after the repository's install step has returned, and reads the rule files again before every turn.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: measured on 2026-12-06 (the report named in A680, item F): the home's `GEMINI.md`, written by setup at 19:53, was in the first turn, and a repository `AGENTS.md` composed mid-conversation was in the next turn; that a file setup writes into the checkout reaches the first turn is inferred from these two and not yet observed.

#### Scenario: The first turn misses a file setup wrote

- **WHEN** setup's log shows the repository's `AGENTS.md` composed before the install returned, and the first turn of that conversation shows no rule block for it
- **THEN** this assumption is void, and the composition must reach the agent another way, such as a rule under `~/.gemini`

### Requirement: A683 — Hermes cuts a context file at its character limit

It is true of Hermes Agent, independent of what this fleet builds, that it cuts `SOUL.md` and a project context file longer than its `context_file_max_chars`, keeping the first 70% and the last 20% of the file.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in `agent/prompt_builder.py` (`_truncate_content`) of `NousResearch/hermes-agent` at `5e3f7bc8`.

#### Scenario: Hermes changes how it cuts

- **WHEN** a Hermes release cuts context files another way, or not at all
- **THEN** this assumption is void, and the `hermes` surface's and the repository file's budgets must be re-derived

### Requirement: A684 — Codex caps the project chain and not the user file

It is true of Codex, independent of what this fleet builds, that project `AGENTS.md` files together are read up to `project_doc_max_bytes`, 32 KiB by default, and that the user-level `~/.codex/AGENTS.md` is read outside that budget.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in `codex-rs/core/src/config/mod.rs` (`AGENTS_MD_MAX_BYTES`) and `codex-rs/core/src/agents_md.rs` (`load_project_instructions`, `new_user`) of `openai/codex`.

#### Scenario: Codex caps the user file

- **WHEN** Codex truncates `~/.codex/AGENTS.md` below its size
- **THEN** this assumption is void, and the `codex` surface needs a budget under the new cap

### Requirement: A685 — apm compile needs the network only for a daily version check

It is true of `apm` 0.39.4, independent of what this fleet builds, that `apm compile` reads its primitives from the local tree and reaches the network only to check for a newer release, at most once a day, with a timeout of 2 seconds whose failure it ignores.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in `src/apm_cli/cli.py`, `src/apm_cli/commands/_helpers.py` (`_check_and_notify_updates`) and `src/apm_cli/utils/version_checker.py` of `microsoft/apm` at `v0.39.4-9-g641743fbc`; in the Antigravity environment of A680, the composition wrote `~/.cache/apm/last_version_check`.

#### Scenario: Composition fails without the network

- **WHEN** `apm-context-compile` fails, or takes more than a few seconds longer, in an environment with no route to GitHub
- **THEN** this assumption is void, and setup's composition must disable the check or run without the network

### Requirement: A686 — Claude Code loads a launch context file whole

It is assumed, unverified first-hand, of Claude Code that it loads `~/.claude/CLAUDE.md` and a repository's `CLAUDE.md` with its imports in full below 4 MiB, warning past a recommended length rather than truncating.
Any requirement whose discharge depends on this assumption SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: Claude Code's [memory documentation](https://code.claude.com/docs/en/memory), as summarised on 2026-12-06 by [noteheld.com](https://noteheld.com/guides/agents-md-size-limits); the documentation itself was not read.

#### Scenario: Claude Code truncates a launch file

- **WHEN** `/context` or the session's warnings show a launch context file under 4 MiB cut short
- **THEN** this assumption is void, and the `claude` surface needs a budget under that cap

### Requirement: A687 — Hermes' default character limit follows the model's window

It is true of Hermes Agent, independent of what this fleet builds, that an unset `context_file_max_chars` is 6% of the model's context window at 4 characters per token, at least 20,000 and at most 500,000 characters, and 20,000 when the window is unknown.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: read on 2026-12-06 in `agent/prompt_builder.py` (`CONTEXT_FILE_MAX_CHARS`, `_dynamic_context_file_max_chars`) and `agent/model_metadata.py` (`CHARS_PER_TOKEN`) of `NousResearch/hermes-agent` at `5e3f7bc8`.

#### Scenario: Hermes changes its default

- **WHEN** a Hermes release changes the floor, the fraction or the ceiling of its default limit
- **THEN** this assumption is void, and the `hermes` surface's and the repository file's budgets must be re-derived

### Requirement: A740 — omp withholds files named AGENTS.md from subagents, but not imported text

It is true of omp 19.8.7, independent of what this fleet builds, that a task subagent receives no context file named `AGENTS.md`, that it receives a `CLAUDE.md` with the text its `@` imports name, and that of an `AGENTS.md` and a `CLAUDE.md` in one directory a session keeps one, or the other one when that one is disabled.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: documented in omp's `docs/context-files.md`; `excludeAgentsMd` in `src/sdk.ts` and `src/task/executor.ts` of `can1357/oh-my-pi` at `268d05b421`; observed on 2026-12-23 with 19.8.7 in a scratch repository, where a fresh session and its subagent both received the text of `AGENTS.md` under the path of `CLAUDE.md`. Which of the two files wins without a setting is not dependable: the same version's `omp render-system` chose `AGENTS.md`, as its documentation says, and its sessions chose `CLAUDE.md`.

#### Scenario: omp changes what subagents receive

- **WHEN** the prompt recorded for a subagent in a composed checkout lacks the repository's text
- **THEN** this assumption is void, and the rules a subagent needs there must reach it another way, such as `.omp/RULES.md`
