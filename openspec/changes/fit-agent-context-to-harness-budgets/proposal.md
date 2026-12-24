## Why

Antigravity cuts each rule file at 24,000 bytes.
Its remote agent gets the first 23,946 of the 37,790 bytes of the user-level context, losing every version-control rule, the jj join's included.
On its first turn it gets no repository context, because `AGENTS.md` exists only once someone enters the dev shell; after that it gets 23,960 of 52,757 bytes.
Hermes and Codex cut too, and nothing in the tree bounds these texts, so each added line pushes another off the end unseen.

## What Changes

**Repository context in place before the first turn** (independent; lands first)
- From: `AGENTS.md` and `CLAUDE.md` appear in an Antigravity checkout only when the dev shell's hook composes them.
- To: `sandbox-setup` composes them in the checkout after activation with the home's `apm-context-compile --auto --if-stale`, which writes the stamp the hook reads, so the hook's later run does nothing when both come from the same commit.
- Reason: the platform reads rule files after the install step and re-reads them every turn.
- Impact: the `antigravity` home gains `apm-context-compile` (8 store paths, 48.1 MB of NAR); the unpublished change `publish-sandbox-closure-pointer` says setup writes nothing into the checkout, and this change makes four generated, git-ignored files the exception.

**Each user-level surface declares a byte budget and a selection of whole fragments**
- From: one text for all eight surfaces and pi, 37,790 bytes, with no limit.
- To: each surface names a budget and an ordered list of whole fragments, filled with what protects shared state first; a check fails when a surface's text exceeds its budget, and evaluating a home warns. `~/.gemini/GEMINI.md` gets 21,600 bytes and holds 20,159: the stop list, every version-control fragment, the subagent contract, scope discipline and the head of `060-communication`, which is split into a head carrying its safety rule and a tail. The others keep every fragment under a 38,000-byte budget that stops growth. There are no short forms.
- Impact: non-breaking for every surface except `GEMINI.md`, which loses text it already loses today.

**A repository `AGENTS.md` that fits the smallest cap that reads it**
- From: 52,757 bytes in the repository tier.
- To: at most 20,000 bytes (19,975), asserted on the fragment sources by a new check and on the written file by the composer; detail that already has a home elsewhere (the size-class mechanics, evaluator measurements, iets classic mode, reference lists) moves to `modules/README.md`, other READMEs and skills, dated run history is dropped, and a pointer stays.
- Impact: every harness reading `AGENTS.md` gets less text; the rules whose breach harms other sessions or shared hosts stay.

**A recomputable inventory**
- `just agents context-sizes` prints each surface's and the repository tier's bytes per fragment from the sources, so no hand-written count of this content has to be kept.

**The mechanism first, the text later**
- The budgets first land just above the present sizes, about 41,000 bytes for the user-level text and 58,000 for the repository's, with every fragment still in every text. The smaller budgets and everything that moves text follow once a test has shown that agents still have the rules they need.

**omp's subagents get the repository's text by a declared choice**
- From: omp gives subagents no `AGENTS.md`; they have the repository's text only because `CLAUDE.md` imports it and omp happens to choose that file.
- To: a tracked `.omp/config.yml` makes omp choose it.

## Capabilities

### New Capabilities

- `agent-context-budget-interface` (interface): the surface declarations, their budgets and fragment selections, the head-and-tail split, the check that holds the repository tier and every selection to its budget, the composer's own check of the size it wrote, and the size report.
  Trust boundary: it guarantees that a user-level file and a composed repository `AGENTS.md` built from a commit whose checks passed are no larger than the budgets declared for them; it does not guarantee that a harness reads them, how it counts or tokenizes them, that a harness's cap stays where its documentation or source put it, or that the selected text is what an agent needs.
- `sandbox-repository-context-interface` (interface): what `sandbox-setup` composes in the checkout, with which program, as whom, within what time, and which files it may write there.
  Trust boundary: it guarantees that setup composes the files before it exits, writes nothing else into the checkout and never changes setup's exit status; it does not guarantee that the platform reads the files on the first turn (A682) or that the checkout is at the commit setup activated.

### Modified Capabilities

- `world-assumptions` (world): the measured, documented and source-read limits of Antigravity, Hermes, Codex and Claude Code, what `apm compile` does on the network, and what omp withholds from subagents, A680 to A687 and A740.

No capability is behavioral: whether an agent sees a rule depends on how the platform reads files, which is world, so the outcome is a witness task rather than a requirement.

The capability `sandbox-closure-pointer-interface` of the unarchived change `publish-sandbox-closure-pointer` states, in its R7b, that `sandbox-setup` writes nothing into the checkout; this change's own capability states the exception, and the two are reconciled when the later of the two changes archives.

## Impact

- `modules/home/modules/agents-md.nix`, `modules/home/tools/agents-md.nix`, `modules/home/ai/pi/default.nix`: per-surface text and its budget warning; the selections and budgets as `flake.lib.agentContext`.
- `modules/home/ai/plugins/agent-context-core/.apm/instructions/060-communication.instructions.md`: split into a head and a tail, sentences unchanged; then this fragment and eight others of the core and vcs tiers lose sentences that explain, or that a skill or README holds, and keep their rules.
- `modules/home/ai/plugins/agent-context-vanixiets/.apm/instructions/`: rewritten and reordered.
- Destinations of moved text: `modules/README.md`, `modules/checks/README.md`, `modules/home/ai/README.md`, `modules/home/ai/plugins/README.md`, `pkgs/by-name/vanixiets-publish/README.md`, `pkgs/disabled/README.md`, `packages/docs/README.md`, two pages under `packages/docs/src/content/docs/`, a new `terraform/README.md` and `pkgs/by-name/comment-gate/README.md`, and a comment in `modules/home/development/jujutsu.nix`; the skills that already hold some of it do not change.
- `checks.x86_64-linux.agent-context-budgets`, new, with its size class; `apm-context-compile` checks the size it wrote; `justfiles/agents.just` gains `context-sizes`.
- `.omp/config.yml`, new and tracked.
- `modules/apps/sandbox-setup{,-select}.sh`, `flake.lib.sandboxSetupProfiles`, `modules/home/users/antigravity/`, and the `claude-sandbox-setup-script` check's rows.
