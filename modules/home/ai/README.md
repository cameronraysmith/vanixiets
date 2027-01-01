---
title: AI agent configuration
created: 2026-08-25
---

## AI agent configuration

Home-manager aspects for AI coding agents: the harnesses themselves, the skill corpus they load, and the context files they read.

Two boundaries here account for most wrong edits in this subtree, and neither is visible from a directory listing.

**Generated outputs versus their generators.** `../tools/agents-md.nix` is the single source for every user-level agent context file: `~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`, and the rest, plus pi's `context` option, which is also what serves atomic through its legacy scan.
Those destination files are nix-managed outputs.
Edit the generator, never the generated file.

`../../lib/agent-context.nix` (`flake.lib.agentContext`) holds, for each of those files, pi's `context` and the repository's own `AGENTS.md`, a budget in bytes and the fragments it lists, in order.
When a text is over its budget, `checks.x86_64-linux.agent-context-budgets` fails, judging every surface and every profile's own lists from the fragments.
Evaluating a home with such a text only warns, so that the text cannot keep a host from being deployed, and says so when a harness is known to cut it.
`apm-context-compile` warns and exits non-zero when the `AGENTS.md` it wrote is over its budget.
Each of the three names the budget's place.
A surface that lists a missing fragment or has no budget fails evaluation.
The commit that raises a budget says what was added and why every session must load it, rather than a README or a skill holding it.
`just agents context-sizes` prints every fragment's bytes and each total against its budget.

A list that omits `core/010-context-composition` gets one line at its head saying that the file is generated, and `flake.lib.agentContext.profiles.<profile>.<surface>` replaces a surface's list in the homes that set `programs.agents-md.profile`.
On workstations the `gemini` list leaves out `core/110-long-running-commands` for lack of room, a known loss: a Gemini session there is not told to capture a long command's output or to announce a long run.
That list is a few bytes under its budget, so `agent-context-budgets` also stops an ordinary edit that lengthens one of its fragments: shorten the same fragment by as much, and leave the removal of a rule to its owner.

omp gives its subagents no `AGENTS.md`, only `~/.omp/agent/RULES.md` and a project's `CLAUDE.md`.
The same generator writes that `RULES.md` from the fragment lines whose beginnings a fragment's frontmatter lists under `ompSubagentRules`; mark a rule there when a subagent breaking it would harm work others share, destroy something or reach outside the machine.
The sentence on reading the nearest `README.md` is marked too, because a repository's own rules of that kind stand in its READMEs.
The `omp-subagent-rules` check bounds the file's size and fails when a marked rule is missing or the file would also reach top-level sessions, which hold the text already.

omp's top-level sessions get a paragraph on tone, its own preset unless `~/.omp/agent/PERSONALITY.md` exists; subagents and `omp -p` get none.
`programs.agents-md.ompPersonality` writes that file, and a blank text fails evaluation because omp would fall back to its preset.
A person sets it in their own profile (`../users/crs58/omp-personality.md`); the Omnigent worker homes, which take nothing from a person's profile, keep omp's preset.
`omp render-system` prints the prompt that a session in the current directory would get.

**Source versus delivered.** Skills are authored under `plugins/<group>/.apm/skills/<skill>/`.
Claude Code, OpenCode, Droid, and Hermes receive read-only nix-store symlinks.
Codex and Pi consume writable real-file copies under `~/.agents/skills`, which are materialized because Codex v0.135.0 skips symlinked skill-file leaves.
Antigravity (the app and `agy`) reads the same copies through `~/.gemini/config/skills.json`, a discovery manifest naming `~/.agents/skills` by absolute path; the rest of `~/.gemini/config` belongs to Antigravity.
Delivered content changes only after a build, so it can retain pre-change content indefinitely after the source is edited, and a nix store path reports a 1970 mtime whatever it contains.
Verify an edit against the source tree and treat delivered content as generated output.

`capabilities.nix` defines `ai-capabilities`, shared by the human `ai` aggregate and dedicated Omnigent workers.
It owns agent settings, skill composition/delivery, and Playwright browser automation.
Harness selection and personal credentials stay outside this aggregate; workers retain their explicit harness imports and credential guards.
The lighter human `agents` aggregate does not import it.

## Children

- `plugins/`: the first-party skill corpus, eighteen apm packages; indexed by its own README.
- `skills/`: composition and delivery of the corpus to each harness's skill directory.
- `playwright-cli/`: the pinned agent CLI; packaging and smoke tests live in `pkgs/by-name/playwright-cli/` at the repository root.
  Its matching upstream skill is a selected Git dependency of `planning-and-development/apm.yml`, delivered through the shared APM composition rather than `aiSkills.extraSkills`.
  The offline compose cache reuses the CLI's source and checks the manifest revision and source version against the package.
  Composition verifies both harness trees against the complete upstream skill directory, including its references.
  Regenerate the planning plugin's lock with `apm install --update -t agent-skills,claude` from that plugin directory.
  APM 0.32 records deployment ownership in this lock; upgrading its former 0.24 lock also reconciles the other dependencies to the revisions already declared in the manifest.
  The repository-root lock instead consumes published plugin paths at `#main`: run `just agents relock` after publication, not to capture unpublished local manifest changes.
- `openspec/`: the OpenSpec CLI, its schema bundles, and vendored artifact refresh.
- `agent-settings.nix`: settings shared across harnesses.

Harness-specific modules, each configuring one agent's settings, hooks, MCP servers, and wrappers: `atomic/`, `claude-code/`, `codex/`, `omp/`, `opencode/`, `pi/`.

Supporting tools these harnesses invoke: `moshi/` (session multiplexing), `tuicr/` (interactive diff review), `worktrunk/` (worktree management).

## Review, cloud sessions and past sessions

Diff review uses tuicr (`modules/home/ai/tuicr/` and the `tuicr` skill); hunk and its `hunk-review` skill were removed, and jj diffs page through delta.
Claude Code cloud sessions are created and steered with `nix run .#claude-cloud-session` and the `sandbox-claude-cloud` skill; `modules/home/users/claude-sandbox/README.md` covers this repository's environments and setup step, and why transcript publishing is disabled (the repository is public).
Past agent sessions are queryable read-only: `nix run .#obs-query` for SQL and full-text search over the `agent` database on magnetite, and `nix run .#langfuse-query` for trace trees, sessions and cost in Langfuse Cloud, which receives nothing new while `flake.lib.sendToLangfuse` is `false`; "Querying agent sessions" in `packages/docs/src/content/docs/development/operations/fleet-observability.md` says which to use.
