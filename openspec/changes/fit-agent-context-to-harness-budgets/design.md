## Context

The fleet's always-loaded agent context is one set of instruction fragments composed two ways.
Nix composes the user-level text: `modules/home/tools/agents-md.nix` strips each fragment's frontmatter and joins, in an explicit list, the 13 fragments of `agent-context-core`, the 3 of `agent-context-vcs` and the 4 of `agent-context-vcs-jj`; `modules/home/modules/agents-md.nix` writes that one text to eight files (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.factory/AGENTS.md`, `~/.gemini/GEMINI.md`, `~/.hermes/SOUL.md`, `~/.omp/agent/AGENTS.md`, `~/.config/crush/CRUSH.md`, `~/.config/opencode/AGENTS.md`), and `modules/home/ai/pi/default.nix` passes it to pi as a ninth consumer.
apm composes the repository's `AGENTS.md`: `apm-context-compile` (`modules/apps/apm-context-compile.{nix,sh}`) copies the fragments of the selected tiers into a staging `.apm/instructions/` and runs `apm compile --target codex`, then writes the one-line `CLAUDE.md` (`@AGENTS.md`).
Its `--auto` takes the repository tier alone when `~/.claude/CLAUDE.md` exists and every tier otherwise; its `--if-stale` exits early when a content hash over the tier, its own store path, the `compilation:` block and every fragment equals `.agents/.context-inputs-sha256`, and every run records `<compiler store path> <tier>` in `.agents/.context-compile-key`.
Three callers run it today: the dev shell's hook (an mtime prefilter against the stamp and key, then `--auto --if-stale`, in `modules/devshells/default.nix`), `just agents context` and its `--full` sibling (`nix run .#apm-context-compile`), and the `claude-sandbox` profile's SessionStart hook, which bounds each repository to 20 s.

Measured on 2026-12-06 at `trunk()` `8f0f9e9794df`, whose fragments equal the working copy's: the user-level text is 37,790 bytes and is byte-identical to stibnite's `~/.claude/CLAUDE.md`; the repository's `AGENTS.md` is 52,757 bytes, 51,593 of fragment text and 1,164 of composer overhead (a header, one source comment per fragment, a footer).
Neither size is bounded by anything in the tree.

An Antigravity remote environment shows what that costs (`logs/agy-devshell-measure-20261206-151605.md`, item F; A680 to A682).
The user-level file is cut at 24,000 bytes: everything from "Dispatch unit and version control mode", at byte 24,636, onward is lost, which is every fragment of the vcs and vcs-jj tiers, while the operating principles' stop list, whose most frequent case is the jj join, survives.
The repository file does not exist on the first turn, because nothing composes it before someone enters the dev shell; once it exists, the agent gets 23,960 of its 52,757 bytes, cut inside "Evaluators", so iets classic mode, the tracked exceptions, the reference repositories, the fleet conventions, the skills architecture and the composition section never arrive.
The `antigravity` profile takes the `agents-md` aggregate (`flake.lib.agentSandboxAggregates`), so `--auto` there composes the repository tier alone, as the report measured.

The other harnesses that read these files document or implement these limits (read on 2026-12-06; this design records them and does not research them exhaustively):

| surface | harness | limit found | source |
|---|---|---|---|
| `~/.claude/CLAUDE.md`, and the repository's `CLAUDE.md` importing `AGENTS.md` | Claude Code | launch files load whole below 4 MiB, with a warning past a recommended length (A686, unverified first-hand) | [Claude Code memory](https://code.claude.com/docs/en/memory), as summarised by [noteheld.com](https://noteheld.com/guides/agents-md-size-limits) |
| `~/.codex/AGENTS.md`, and project `AGENTS.md` files | Codex | the project chain shares `project_doc_max_bytes`, 32 KiB by default; the user file is loaded outside it (A684) | `codex-rs/core/src/config/mod.rs` (`AGENTS_MD_MAX_BYTES`) and `codex-rs/core/src/agents_md.rs` in the local copy of `openai/codex` |
| `~/.factory/AGENTS.md` | droid | none found in a quick search | — |
| `~/.gemini/GEMINI.md`, and the repository's `AGENTS.md` | Gemini CLI; Antigravity | Gemini CLI documents none; Antigravity cuts each rule file at 24,000 bytes and shares a 20,000-token budget among always-on rules (A680, A681) | [Antigravity rules](https://antigravity.google/docs/rules/), [remote agents](https://antigravity.google/docs/remote-agents#rules-and-skills) |
| `~/.hermes/SOUL.md`, and a project `AGENTS.md` | Hermes | `context_file_max_chars`: unset, 6% of the model's window at 4 characters per token, at least 20,000 and at most 500,000 characters; past it the head 70% and tail 20% are kept (A683, A687) | `agent/prompt_builder.py` at `5e3f7bc8` in the local copy of `NousResearch/hermes-agent` |
| `~/.omp/agent/AGENTS.md` | omp | none found; a user file whose paragraphs a project file contains is dropped (the comment in `modules/home/tools/agents-md.nix`) | — |
| `~/.config/crush/CRUSH.md` | crush | none found in `internal/` of the local copy | — |
| `~/.config/opencode/AGENTS.md` | opencode | none documented | noteheld.com survey |
| pi's `context` option | pi | not checked | — |

The readers of the repository's `AGENTS.md` with the smallest caps are Hermes, whose floor is 20,000 characters when it does not know the model's window, and Antigravity at 24,000 bytes; Codex's 32 KiB chain is larger, and today's 52,757-byte file exceeds it too.

The rest of the facts this design uses come from the two changes it builds on: the platform, its install step and the `antigravity` profile from `bootstrap-antigravity-sandbox` (its design D1, D2 and D5, A611 to A624), and setup's pointer mode, its background prefetch and its rule that setup writes nothing into the checkout from `publish-sandbox-closure-pointer` (its R7b and design D9, whose last paragraph left this question to a change about the platform's agent context).

## Goals / Non-Goals

**Goals:**
- No harness that reads a fleet context file cuts it: each file is no larger than a budget chosen below the smallest cap known for the harnesses that read it.
- An Antigravity agent has the repository's context on its first turn.
- What fills a budget is decided per fragment and is visible in one table that a command recomputes.
- What leaves the always-loaded text moves to a place an agent is sent to, with a pointer, and nothing an agent needs to avoid harming other sessions, shared hosts or the queue leaves.

**Non-Goals:**
- A per-harness project file: Antigravity reads `AGENTS.md` and `GEMINI.md` alike (A680), so a second file would spend the same token budget twice.
- Changing the text of the core, vcs and vcs-jj fragments; the one division this change makes, `060` into a head and a tail (D3), moves sentences unchanged, and the fragments' owner makes the cut.
- Keeping `--full` composition, for a clone without a home profile, under any cap; D3 fixes only its order.
- Changing what Claude Code's cloud sessions compose; their SessionStart hook already composes the repository file.

## Decisions

### D1: A surface's budget and selection are flake data, checked at composition and in CI

- **Choice**: `flake.lib.agentContext.surfaces.<surface>` holds `budget`, in bytes, and `fragments`, an ordered list naming `<package>/<fragment>`; `flake.lib.agentContext.profiles.<profile>.<surface>` may replace a surface's list for one home profile. `programs.agents-md` composes each surface's text from its own list, evaluation warns with the surface's name, size and budget when a text exceeds its budget, and names the harness that will cut it where its cap is known (`cap` in the surface), while a missing fragment or a missing budget fails evaluation, and pi's `context` takes the `pi` surface's text. `checks.x86_64-linux.agent-context-budgets` (D5) sums the same lists, every profile's included, from the fragment files, and fails on a text over its budget.
- **Rationale**: length fails in the check and only warns in a home, because every deploy evaluates a home and a text a few bytes long must not keep a host from being deployed; a budget belongs to the harness that reads the file, and only the composer sees the final text. Holding selections as flake data lets the check and the size report (D7) read them without evaluating any home configuration, and lets a profile whose environment cannot apply a tier say so in one place.
- **Alternatives considered**: home-manager options alone (the check would have to evaluate a home configuration, about 2.4 GiB per evaluation on this fleet); one budget for every surface (the smallest cap would then shorten Claude Code's text for Antigravity's sake); a second hand-written text per surface (two texts to keep true).
- **Boundary**: source versus delivered: the selections are evaluated into each home's files, so a change reaches a harness at the next activation of that home.

### D2: The budgets

| surface | cap that binds it | budget | margin under the cap | text under this design |
|---|---|---|---|---|
| `gemini` | Antigravity, 24,000 bytes per file | 21,600 | 2,400 (10%) | 20,159 (workstations), 10,605 (the `antigravity` profile) |
| `claude`, `codex`, `droid`, `omp`, `crush`, `opencode`, `pi` | none found | 38,000 | — | 37,790 |
| `hermes` | 20,000 characters, or 6% of the window (A687) | 38,000 | 10,000 under the 48,000 a 200,000-token window gives | 37,790 |
| repository `AGENTS.md` | Antigravity's 24,000 bytes; Hermes' 20,000-character floor | 20,000 | 4,000 (16.7%) under Antigravity; none under Hermes' floor, where one byte over loses about 2,000 characters from the file's middle (A683) | 19,797 projected (D4) |

- **Choice**: as tabled. A budget with no cap behind it is today's size rounded up, so the text cannot grow without a fragment leaving it or a budget being raised in review. The repository budget is 20,000 whatever Hermes' window turns out to be.
- **Rationale**: the 10% margin on `gemini` absorbs a fragment edit without a second round. The repository budget meets Hermes' floor, since a byte count is never smaller than the character count of the same UTF-8 text, and leaves a sixth of Antigravity's cap for growth that has to be argued for.
- **Alternatives considered**: a `hermes` budget of 18,000 with its own selection, if the fleet's Hermes does not know its models' windows; that is a question for the session that maintains the Hermes setup, not for the repository file.

### D3: A budget is filled with whole fragments, harm first; `060` is the one split

- **Rule**: there are no short forms. A budget is filled first with the fragments that protect shared state or another person's decision, then with the heads of quality fragments, then with tails and whole quality fragments; a whole fragment is left out before a fragment carrying a safety rule is divided, and a version-control fragment is never divided or left out where version control applies. The only division of a fragment is a split into a head and a tail, two ordinary fragments in the same package: sentences move unrewritten, the two halves sum byte for byte to the original apart from the cut, each rule in the head is complete alone, the fragment's owner makes the cut, and it is reviewed as a move. A surface under a budget lists the head; others list both. A further split is made only when a table shows room worth filling or a budget that whole fragments cannot meet.
- **The split now**: `060-communication` holds a safety rule inside a quality fragment: "Silence never adopts a recommendation that is destructive, irreversible, security-sensitive, or spends money — those always require explicit words", which `050` does not cover for spending money or for silence not being consent. Its head is the heading and that sentence together with the one it excepts, "When two or more questions genuinely block progress, … silence on a number means the recommendation stands" (442 bytes); its tail is the rest (4,546). Every surface takes the head.
- **`050` is never shortened**: every surface takes it whole, because it holds the one stop list that `120` and the `collaborative-inquiry` skill point to. If it ever has to shrink, the sentence glossing the four principles goes first, then the `inquiry-case:` sentence; the two opening questions, the sentence licensing a rule's reason over its letter, and the stop list stay together.
- **`gemini`**: the composer's generated-file line (below), `050`, the three vcs fragments, the four jj fragments, `120`, the head of `060`, and `090`, in that order: 20,159 bytes. Left out whole: `010`, `020`, `030`, `040`, `070`, `080`, `100`, `110`, `140` and the tail of `060`. `020` does not fit beside them (it would make 22,273). The `antigravity` profile's list also leaves out the jj tier, because its checkout is a plain git clone with no `.jj/` (the report's item D): 10,605 bytes, and its spare bytes stay unspent unless the person asks.
- **`120` is in**: Gemini CLI's main agent delegates to subagents exposed as tools (`docs/core/subagents.md` of `google-gemini/gemini-cli`), and Antigravity documents built-in and custom subagents ([Custom subagents](https://antigravity.google/docs/subagents)), so both dispatch and both receive. Were `120` ever left out of a surface, a brief to a session on that surface would have to carry the contract clause itself, since its receiving half (when to return and ask, proceeding on a stated default, what the report leads with) matters to any session another agent drives.
- **The generated-file line**: with `010` left out, nothing in the file says it is generated, so the composer puts one line first on any surface whose list omits `010`: "This file is generated from the `agent-context-*` fragments of the vanixiets repository; an edit here is overwritten at the next home activation." (147 bytes with its blank line). This is composer output, like apm's header on the repository file, not a fragment.
- **Order elsewhere**: unbudgeted surfaces keep today's order, with the head of `060` before its tail. `--full` composition puts the repository tier first and then every user-level fragment in this harm-first order: `gemini`'s list, then the rest.
- **Rationale**: the core tier alone is 24,636 bytes, so the whole set cannot fit 21,600. Version control and the stop list are where a missing rule harms another session; `020`, `030`, `080` and `110` cost quality when missing, and an agent reaches what they point to through the skills catalogue.
- **Alternatives considered**: short forms beside their long forms (two texts of one rule to keep true); `jj/020` shortened (a version-control fragment); dropping `120` to fit `020` (both harnesses dispatch); for a future case where whole fragments cannot fit, splitting a fragment into a head carrying its rules and a tail carrying detail and reasons, which is the mechanism above and is not needed beyond `060` now.

### D4: The repository file keeps what an agent needs before it knows to look

- **Choice**: the repository tier keeps what the repository is, its layout and where the rest lives; the commands; the rules whose breach harms others (the queue and `just publish`, the jj join, the lock and `CLAN_NO_COMMIT`, running hooks on one's own paths, live steps on a person's Mac, where runtime tests and many-attribute evaluations and builds may run, the Mac evaluation rule); and the conventions an edit in `modules/` needs first. The rest moves as the inventory below lists, and six pointers are added, P1 opening the file. The fragments are reordered so that what is cut first matters least: the README-first rule and the pointer index (P1), then overview and layout; then the shared-state rules (version control, jj, Mac live steps, runtime-test hosts, evaluation and build locks, the iets classic pointer); then building and checking; then fleet conventions; then skills and issue tracking; then composition and tracked exceptions; and the reference-repository lookup last.
- **Rationale**: an agent that knows to look can open `modules/README.md`; what it cannot open is a rule it does not know exists. The rule that sends it there, read the nearest `README.md` before working in a directory, is in `core/020-session-protocol`, which `gemini` leaves out, so P1 states it as the repository file's first sentence and every harness that reads the file gets it. Most of what moves is already in its destination: `modules/README.md` §Evaluators, its subsection §iets as `nix` for an opted-in user, and §Size classes hold most of the moved terms, so much of the move is deletion from the fragments; §Size classes and the iets subsection are split into subsections (declaring and measuring a class, the gate, the weekly run, the alert rules; detection, what evaluates in iets, the traps, the switches) so each pointer names the part an agent needs.
- **Alternatives considered**: a second, smaller repository tier selected for Antigravity (the repository file is one file for every harness, so a per-harness variant would be a per-harness project file); keeping the size-class table in the repository file (the user-level fragment `110` already carries the classes, and the gate names a missing one).

### D5: The check reads files and evaluates nothing

- **Choice**: `checks.x86_64-linux.agent-context-budgets` is a `runCommand` over a file set of the four `agent-context-*` packages' `.apm/instructions/` and the root `apm.yml`, with the selections and budgets of D1 passed as a JSON file. Its builder strips frontmatter as both composers do, sums each surface's selection, and projects the repository file as the tier's fragment bytes plus an overhead model (a fixed header and footer, plus one source-comment line per fragment computed from its file name); it prints the per-fragment table and fails when any total exceeds its budget or a listed fragment does not exist. It is one attribute on one system, declared `medium` with `measured = false` in `testSizes.checks` until it has three runs.
- **Rationale**: the composed repository file is outside Nix (apm writes it at shell entry), so the gate must hold its sources. The check's key set is one literal name, and its result is identical on every system, so it is gated to `x86_64-linux` (`preferences-nix-checks-architecture` §Key-set strictness, §System gating). Passing the selections as data rather than evaluating a home keeps its evaluation to serialising one attribute set; the files are read by the builder.
- **Alternatives considered**: running `apm compile` in the build (exact, but apm's start-up reaches for the network and its version is a second input to pin); a warning in the home module only (it stops nothing, and covers the user-level files but not the repository's).
- **Boundary**: source versus delivered: the check holds the sources; whether a harness receives the composed text is A680 to A687.

### D6: Setup composes the repository file before the install step returns

- **Choice**: `flake.lib.sandboxSetupProfiles.<profile>` gains `repositoryContext`, true for `antigravity`. For such a profile, `sandbox-setup` runs, after a successful activation and before any step it runs in the background, `timeout 30 <home>/.nix-profile/bin/apm-context-compile --auto --if-stale` as the profile's user with `HOME` set to its home, in the git top level of its working directory when that directory holds an `apm.yml` named `vanixiets`, and appends one marker line to `setup.log` with the exit status, the seconds and the composed file's size against its budget (D9); a failure or timeout is logged and never changes setup's exit status. The step lives in `sandbox-setup-select.sh`, which only `sandbox-setup` includes, so `claude-sandbox-setup`'s script stays byte-identical. The `antigravity` home adds `apm-context-compile` to `home.packages`, as `claude-sandbox`'s hook already references it.
- **Rationale**: the install step runs from the repository root (A622), and the platform assembles the first turn after the install returns and re-reads rule files every turn (A682), so composing in the foreground puts the file in front of the first turn [inference: the report saw the user-level file there and the repository file only after it appeared; a task observes it]. Composing with the same compiler the checkout's dev shell uses at the same commit writes the stamp and key the hook compares, so the person's first entry runs nothing; when setup's commit and the checkout's differ, the hook recomposes once in about 2.6 s from the checkout's own fragments, so the two can never leave different files behind. Composition reads only the clone's fragments, the root `apm.yml` and the composer's closure; apm's only network access is a daily version check bounded at 2 s whose failure it ignores (A685).
- **Closure**: the `antigravity` home generation at `trunk()` has 1,666 paths and neither `apm` nor `apm-context-compile`; `claude-sandbox`'s has 746 and both. Adding the composer adds 8 paths, 48.1 MB of NAR, 43.1 MB of it `apm-0.39.4` (narinfo sizes from `cache.scientistexperience.net`, which served all eight), about 2.3 s at the 21 MB/s link of A675.
- **Amendment**: `publish-sandbox-closure-pointer`'s R7b says setup does not write into the checkout. Its reasons (the hook writes `.git/config` and hook links and runs on every load, and approving the directory is the person's act) do not reach these four files: they are git-ignored outputs that the hook would write identically, nothing in `.git/` changes, and nothing is approved. This change's `sandbox-repository-context-interface` states the exception, and R7b is reconciled when the later change archives.
- **Alternatives considered**: composing in `scripts/sandbox-bootstrap.sh` (it holds only what must run before Nix exists, by that change's design D5); a Nix-built `AGENTS.md` copied into the checkout (a second composer); the setup app's own closure carrying the composer (it would also grow `claude-sandbox-setup`, which composes through its hook already).
- **Boundary**: source versus delivered: setup runs from `main` and the fragments come from the checkout, so a fragment edit on a branch reaches the agent the moment the checkout holds it.

### D7: The inventory is recomputed, never maintained

- **Choice**: `just agents context-sizes` evaluates `flake.lib.agentContext` and prints, for each surface and profile variant and for the repository tier, each fragment's bytes after frontmatter, the total and the budget; the check's log prints the same table. The paragraph-level inventory below is this design's snapshot at `8f0f9e9794df`, computed by splitting each fragment into lines and matching each moved line's code spans and figures against its destination's text, and is not kept current.
- **Rationale**: hand-written counts of this content have drifted before (`50-ai-agent-and-skills-architecture` says so of the skill count).

### D8: Tokens are estimated with an OpenAI tokenizer, and the sum stays near a third of the budget

- **Choice**: tokens were counted with `tiktoken` (`o200k_base`, with `cl100k_base` within 0.2%); Gemini's tokenizer was not available, so these counts stand in for it and the margin below is meant to cover the difference.
- **Figures**: today the whole files are 7,882 (user-level, 4.79 bytes per token) and 12,912 tokens (repository, 4.09), 20,794 together, over the 20,000-token budget of A681; what Antigravity keeps after its cut, 23,946 and 23,960 bytes, is about 5,000 and 5,860 tokens. Under this design the `antigravity` profile's `GEMINI.md` (10,605 bytes) and `AGENTS.md` (19,797 projected) come to about 2,214 and 4,840 tokens, 7,054 together; at a pessimistic 3 bytes per token they would be 10,134.

### D9: The composer checks the size it wrote

- **Choice**: `apm-context-compile` compares the byte count of the `AGENTS.md` it wrote with `flake.lib.agentContext.repository.budget`, built into its script, and when it is larger prints a warning naming both numbers and exits non-zero after writing; the dev shell's hook reports that as it reports the composer's other failures, and setup's marker line records the size and the budget. A `--full` composition has no budget and prints its size.
- **Rationale**: the check of D5 guards landing on the sources, but its overhead model has only 203 bytes of margin under the projection; the composer is the one place that sees the real file, so a change of apm's header or footer shows there first.
- **Alternatives considered**: the check alone (an apm update that lengthens the overhead lands unseen); failing composition without writing (an agent would lose the whole file over a few bytes).

### D10: The mechanism lands before any text moves

- **Choice**: the first landing gives every surface the whole list of fragments and a budget just above its size at the commit it lands on, rounded up to the next 1,000 bytes with at least 400 to spare (41,000 for each user-level surface and 58,000 for the repository's `AGENTS.md` by today's measurement), together with the check, the composer's warning and the size report. The budgets of D2, the `gemini` lists, the split of `060` and the shortened repository tier land after it, once the person has seen whether agents still have the text they need (task 1.5).
- **Rationale**: the mechanism is safe to land by itself, because no harness receives a different text, and it stops the growth that made this design's figures old within weeks. Moving text is the part that can take a rule away from an agent, so it waits for evidence.
- **Raising a budget**: the commit that raises one says what was added and why every session must load it, rather than a README or a skill holding it. Two pull requests that each fit can exceed a budget together; the second then fails in the queue, which is correct, and the check's message names the place to look.
- **Measured on 2026-12-23** at main's `bb7c22f65ffc`, the lines on secrets and on stopping processes included (fragments after frontmatter): the user-level text is 40,568 bytes, 2,777 more than on 2026-12-06, in `030`, `050`, `060`, `100`, `110` and `120`; the repository's fragments are 55,912 bytes, 4,311 more, in `10`, `15`, `16` and `60`, and the composed file is 57,067. The 38,000 bytes D2 gives the uncapped surfaces are therefore already exceeded, and their budget stays 41,000 until text leaves them. The `gemini` list of D3 comes to about 21,120 bytes, still under 21,600, and to about 11,570 for the `antigravity` profile. The inventory below is the snapshot of 2026-12-06 and is recomputed before the text moves (task 1.6).
- **Alternatives considered**: landing the mechanism with D2's budgets (it could not land before the text moves, so the texts would grow unseen until then).

### D11: omp's subagents get the repository's text through `CLAUDE.md`, by a declared choice

- **Choice**: a tracked `.omp/config.yml` disables the context file `context-file:project:AGENTS.md`, so omp always takes the repository's `CLAUDE.md`, whose one line imports `AGENTS.md`.
- **Rationale**: omp gives a subagent no file named `AGENTS.md`, but does give it text that `CLAUDE.md` imports (A740). A top-level session keeps one of the two files, which stand in one directory at equal priority; today it keeps `CLAUDE.md`, and so do its subagents, but only by the order in which omp loads its providers, against omp's own documentation. If that order changed, every subagent would lose the whole repository text without any message. omp documents that a disabled file leaves its place to the other one.
- **Cost**: every subagent receives the whole repository text, 57,067 bytes today and at most 20,000 once the tier is shortened. That is already so; this decision makes it deliberate.
- **At each omp bump**: the proof of task 5.5 is repeated, because a version bump is what would break the selection silently.
- **Alternatives considered**: relying on the present order; repeating the rules in `.omp/RULES.md` (a second copy, always resent); removing `AGENTS.md` (Codex, Antigravity and Hermes read it).
- **Boundary**: `~/.omp/agent/RULES.md`, which carries the protective lines of the user-level fragments to subagents, is composed from marked lines and has its own limit, held by `checks.x86_64-linux.omp-subagent-rules`; it is not a surface of D1.

## Inventory

### User-level fragments by surface

Bytes are as composed, each fragment followed by the newline that joins it to the next; the last fragment's is not in the 37,790 total. `060` appears as the head and tail of D3; on the unbudgeted surfaces the two sum to today's `060` apart from the cut.

| fragment | bytes as composed | claude, codex, droid, omp, crush, opencode, pi, hermes | gemini (workstation profiles) | gemini (antigravity profile) |
|---|---|---|---|---|
| composer's generated-file line (D3) | 147 | — | yes | yes |
| `core/010-context-composition` | 610 | yes | — | — |
| `core/020-session-protocol` | 2,114 | yes | — | — |
| `core/030-development-guidelines` | 1,330 | yes | — | — |
| `core/040-temporal-provenance-awareness` | 767 | yes | — | — |
| `core/050-operating-principles` | 3,036 | yes | yes | yes |
| `core/060-communication-head` | 442 | yes | yes | yes |
| `core/060-communication-tail` | 4,546 | yes | — | — |
| `core/070-compositional-architecture-and-type-discipline` | 2,006 | yes | — | — |
| `core/080-code-comments` | 1,943 | yes | — | — |
| `core/090-scope-discipline` | 616 | yes | yes | yes |
| `core/100-orchestrator-mode` | 978 | yes | — | — |
| `core/110-long-running-commands` | 2,780 | yes | — | — |
| `core/120-subagent-dispatch-contract` | 2,763 | yes | yes | yes |
| `core/140-agent-teams` | 705 | yes | — | — |
| `vcs/010-dispatch-unit-and-version-control-mode` | 602 | yes | yes | yes |
| `vcs/020-commit-behavior-override` | 602 | yes | yes | yes |
| `vcs/030-stacked-landing-protocol` | 2,397 | yes | yes | yes |
| `jj/010-dispatch-protocol-jj-mode` | 387 | yes | yes | — |
| `jj/020-making-changes-in-jj-managed-or-colocated-repos` | 6,157 | yes | yes | — |
| `jj/030-working-copy-hazards` | 648 | yes | yes | — |
| `jj/040-worktree-interop-and-external-frameworks` | 2,362 | yes | yes | — |
| total | | 37,790 | 20,159 | 10,605 |

The session that last changed `050-operating-principles` and `120-subagent-dispatch-contract` (main at `1ee22b48`) reports that it took the text from 35,992 to 37,790 bytes; with `050` and `120` taken whole by every surface, nothing here depends on those additions.

### Repository fragments

The projection keeps every line not listed below word for word and adds the six pointers. It also keeps the line on Mac builders (`They build only on Stibnite: with no Mac builder reachable they fail, and nothing lands.`), `A difference is a finding: report the attribute and both drvPaths …`, and the Mergify line (`Mergify no longer lands anything`, the only always-loaded statement of it, while this repository's `Change-Id` trailers trigger the `mergify-stack` skill); adds to the kept line on the host evaluation lock the clause "and a second evaluation started beside it only queues too"; keeps the `--store` trap as one sentence without its date and log, "`nix build --store ssh-ng://pyrite… --builders ''` from another host does not keep a build on Pyrite: the flag does not reach Pyrite's daemon." (145 bytes); and shortens the `just check-fast` line to "… and is the normal local loop; `just help` gives its parameters." (131 bytes of 295).

| fragment today | bytes today | moved or dropped | pointers added | projected kept |
|---|---|---|---|---|
| `10-repository-overview.instructions.md` | 22,758 | 13,114 | 1,219 | 10,918 |
| `15-nix-evaluators.instructions.md` | 7,115 | 5,624 | 813 | 2,300 |
| `16-nix-classic.instructions.md` | 4,974 | 4,966 | 0 | 0 |
| `20-file-provenance.instructions.md` | 2,577 | 1,930 | 0 | 643 |
| `30-reference-repositories.instructions.md` | 5,182 | 4,264 | 223 | 1,132 |
| `40-fleet-and-user-conventions.instructions.md` | 2,810 | 659 | 0 | 2,150 |
| `50-ai-agent-and-skills-architecture.instructions.md` | 3,815 | 3,284 | 0 | 528 |
| `60-agent-context-composition.instructions.md` | 2,362 | 1,297 | 0 | 1,064 |
| composer overhead (header, source comments, footer) | 1,164 | | | 1,062 |
| composed `AGENTS.md` | 52,757 | | | 19,797 |

A budget of 19,500 would leave room under Hermes' floor, but the kept text does not fit it: 297 more bytes would have to go, and the candidates are the `preferences-nix-development` line (310 bytes, which states the rule against redirecting an input's nixpkgs with `follows`) or the two username-convention lines (278, which matter when editing a module that hardcodes a user). Open Questions holds the choice.

### What leaves the repository file

The outcome column says what happens to each piece: `present` when every code span and figure of the piece is already in its destination; `to add` when some are not, with the count found, and the missing text is added in the pull request that removes it; `dropped` when the destination already states the rule and the piece is history or restatement, with the reason; and, for one row, `kept` in a shorter sentence. Of 35,138 bytes leaving, 1,987 are dropped.

| piece (opening words) | from | bytes | destination | outcome | why an agent does not need it before knowing to look | left behind | risk |
|---|---|---|---|---|---|---|---|
| Hosts are composed from named aspects … | 10 | 275 | `modules/README.md` §The unit / §Kinds of thing | to add (0/1 terms present) | Vocabulary for how hosts are composed; needed only when editing `modules/`, where the README is read first by rule. | none; line 4's README pointer stays | none |
| `pkgs/disabled/` holds derivations parked out of … | 10 | 140 | `pkgs/disabled/README.md` (exists) | present | Says why `pkgs/disabled/` exists; matters only to someone opening that directory. | none | none |
| Many, particularly those built through `mkStructuralCheck` … | 10 | 358 | `modules/checks/README.md` §What every check here carries | to add (2/6 terms present) | Which checks carry `passthru.meta.description`; matters only when reading or writing a check. | none; `Check definitions live under modules/checks/` stays | none |
| Two invariants carry most of that … | 10 | 270 | skill `preferences-nix-checks-architecture` §Key-set strictness, §System gating | present | Restates the two invariants the kept sentence after it sends the reader to the skill for. | the kept sentence naming the skill | none |
| Every pull request still evaluates each … | 10 | 315 | `modules/README.md` §Where a runtime test runs | to add (1/2 terms present) | How runtime tests are evaluation-gated; matters only when adding a runtime test. | P2 | none |
| `nix build --store ssh-ng://pyrite… --builders ''` … | 10 | 270 | — | kept as one 145-byte sentence without its date and log; `modules/README.md` cites the evidence from `openspec/changes/declare-test-size-classes/tasks.md` (task 1.6) | The date and the log are history; the prohibition is not, because the flag silently sends the build to Magnetite. | the kept sentence | none |
| The clones are darwin clone tests, … | 10 | 315 | `modules/README.md` §On-demand darwin clone tests | to add (3/5 terms present) | How to run a darwin clone test; the kept rule says one is required first. | P4 | none |
| The test size classes of the … | 10 | 2,322 | `modules/README.md` §Size classes; skill `preferences-nix-checks-architecture` `references/test-sizes.md` | to add (10/11 terms present) | How classes map onto this repository's runners and what a class may touch; the user-level `110` carries the classes and the gate names a missing one. | P2 | low; the gate names a missing class |
| `fleet-ingress` is medium (its script measured … | 10 | 1,789 | — | dropped, but for one rule: the figures are in `modules/README.md`'s per-test sections and in `openspec/changes/declare-test-size-classes` and the `test-sizes.md` reference, not all in commit messages or the telemetry store, which holds no on-demand run; no size class rests on them. The sentence that `fleet-ingress` is the test to run for a change to what the collectors filter, route or store is carried to `modules/README.md` §`fleet-ingress`, as §`devloop-ingest` already has its own | Dated run times of four runtime tests. | none | none |
| Pyrite's `enormous-tests.timer` starts `enormous-tests.service` on Sundays … | 10 | 4,519 | `modules/README.md` §Size classes; skill `preferences-nix-checks-architecture` `references/test-sizes.md` | to add (43/59 terms present) | The weekly enormous run, the declarations, the gate's mechanics and the alert rules; an agent needs only that a class must be declared, which the gate enforces by name. | P2 | low; the gate names a missing class |
| Documentation has its own lane under … | 10 | 194 | `packages/docs/README.md` | to add (4/8 terms present) | The docs module's recipes; matters only when working under `packages/docs`. | none | none |
| Two active default-branch rulesets gate it: … | 10 | 185 | `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` | present | Which statuses the rulesets require; the kept line on the aarch64-darwin checks says what a green build means. | none | none |
| The generated body reflows each commit … | 10 | 176 | `pkgs/by-name/vanixiets-publish/README.md` | to add | How the publish app formats a PR body; owned by the app. | `just publish` sentence stays | none |
| `gh-queue-open-prs` evaluates every open PR against … | 10 | 169 | `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` | to add (1/2 terms present) | A bulk-enqueue tool for people triaging the queue. | none | none |
| The emergency switch is `attribute = … | 10 | 296 | `modules/README.md` §Gated checks that need no runtime host | to add (2/4 terms present) | The emergency switch is the person's to throw, not an agent's. | none | none |
| `nixbot-logs` (`modules/home/tools/commands/dev/nixbot-logs.nix`, in the `tools` home … | 10 | 304 | `packages/docs/src/content/docs/development/operations/fleet-observability.md` | to add (1/4 terms present) | Reading nixbot's logs; needed once a build fails, when the observability page is the place to look. | P1 | none |
| The home-manager jj configuration (`modules/home/development/jujutsu.nix`) defines … | 10 | 297 | `modules/home/development/jujutsu.nix` option description (the alias is defined there) | to add (8/10 terms present) | Why `trunk()` resolves as it does; the kept next sentence gives the fix. | the kept pin sentence | low |
| In a jj checkout with nothing … | 10 | 572 | new `pkgs/by-name/comment-gate/README.md` | to add (0/5 terms present) | How the comment gate's hook chooses what to judge in a jj checkout; the user-level code-comments fragment states the rule for every repository. | `prek run --files` sentence stays | none |
| A host with a known memory … | 15 | 549 | `modules/README.md` §Evaluators and its subsections | to add (7/8 terms present) | How a host's evaluator and worker bound are chosen, how to tell which one runs, and what iets refuses: met only when running or debugging an evaluation, and `modules/README.md` §Evaluators carries the same facts. | the kept pointer to `modules/README.md` §Evaluators | low |
| nixbot on magnetite evaluates pull requests … | 15 | 2,083 | `modules/README.md` §Evaluators and its subsections | to add (18/25 terms present) | nixbot's own evaluator, PATH lag and the iets differences; same destination, already present there. | as above | contestable (lock behaviour) |
| It runs one build at a … | 15 | 816 | `modules/README.md` §Evaluators and its subsections | to add (10/14 terms present) | How the build lock waits, the old magnetite lock, and the dated memory peaks. | the kept build-lock rule | low |
| `just nix eval-identity [systems] [rev] [workers] … | 15 | 1,312 | `modules/README.md` §Evaluators and its subsections | to add (10/11 terms present) | The eval-identity oracle and the `update-iets` procedure; needed only for an evaluator change, which the README routes. | P5; the kept sentence on reporting a difference | low; P5 keeps the queue rule |
| An evaluation-cost number is evidence only … | 15 | 864 | `modules/README.md` §Evaluators and its subsections | to add (2/4 terms present) | The rules for evaluation-cost numbers; needed only when measuring, which the skill's `evaluation-cost.md` governs. | none | low |
| `nix` as iets classic mode … | 16 | 4,966 | `modules/README.md` §iets as `nix` for an opted-in user | to add (38/71 terms present) | iets classic mode is on for one user on one host; its traps cost time, and the two rules that reach other agents or hosts stay as a pointer. | P3, with the drvPath trap, the detection test and `IETS_CACHE` | contestable (shared host artifacts) |
| Generated agent context files … | 20 | 1,238 | `modules/home/ai/plugins/README.md`, new §Agent context composition | to add (7/14 terms present) | Says the generated files are generated and ignored, which the composition section keeps saying; and which per-checkout directories are not ignored. | the kept composition sentences | none |
| `terraform/.terraform/`, `terraform/.terraform.lock.hcl`, `terraform/config.tf.json`, `terraform/tfplan`, and the … | 20 | 465 | new `terraform/README.md`; `manifests/` names its generator in the CUE source | to add (0/8 terms present) | Which terraform and manifest files are generated; matters only inside those directories. | none | none |
| `.agents/` holds generated state: the composition … | 20 | 227 | `modules/home/ai/plugins/README.md`, new §Agent context composition | to add (3/6 terms present) | What `.agents/` holds; the kept lines on `environment.json` and on `.agents/skills/` carry the parts an agent acts on. | kept lines 219-220 | none |
| Magnetite, pyrite and stibnite do: their … | 30 | 273 | skill `dependency-source-acquisition` (shared-tree reference) | present | How the shared ghq tree is written and hydrated; a read that needs absent content fails with a message naming the fix, and the skill owns the procedure. | kept lookup rules | low; the refusal names the fix |
| In the shared tree the writer … | 30 | 1,228 | skill `dependency-source-acquisition` (shared-tree reference) | to add (14/15 terms present) | How the shared ghq tree is written and hydrated; a read that needs absent content fails with a message naming the fix, and the skill owns the procedure. | kept lookup rules | low; the refusal names the fix |
| For clan orchestration, secrets, and networking: … | 30 | 1,926 | new `modules/README.md` §Reference repositories | to add (0/34 terms present) | Lists of upstream repositories worth reading, by topic. | P6 | none |
| Domain modeling sources … | 30 | 837 | `modules/home/ai/plugins/README.md` §Corpus orientation / §Delivery pipeline | present | Which books the domain-modeling skills synthesize. | P6 | none |
| Every account on every host has … | 40 | 417 | `modules/README.md` §Shared CLI capabilities | to add (5/11 terms present) | Host inspection tools. | none | none |
| The `structure-aspect-parts` check fails a class-wide … | 40 | 242 | `modules/README.md` §Where an addition goes | to add (2/4 terms present) | A check that fails by name when its rule is broken. | kept `§Where an addition goes` sentence | none |
| The corpus size is computed, not … | 50 | 1,392 | `modules/home/ai/plugins/README.md` §Corpus orientation / §Delivery pipeline | to add (14/15 terms present) | How the skill corpus is counted, published and composed; matters only when editing a skill package, where the plugins README is read first. | kept skills-source sentences | none |
| `modules/home/ai/` also holds per-harness home-manager modules … | 50 | 939 | `modules/home/ai/README.md` §AI agent configuration | to add (2/11 terms present) | Per-harness modules, diff review, cloud sessions and session queries. | P1 | none |
| Instructions packages are a separate primitive … | 50 | 464 | `modules/home/ai/plugins/README.md`, new §Agent context composition | to add (4/5 terms present) | That instruction packages are a separate apm primitive; part of how this file is made. | kept composition sentences | none |
| The `beads-issue-tracking-and-session-workflow` apm package still exists … | 50 | 284 | `modules/home/ai/plugins/README.md` §Corpus orientation / §Delivery pipeline | to add (1/6 terms present) | The beads package's remaining skills. | none | none |
| The generated file carries a source … | 60 | 198 | — | dropped: the source comments it describes say the same thing where they appear | The source comments explain themselves. | none | none |
| The inputs are this tier's fragments, … | 60 | 1,099 | `modules/home/ai/plugins/README.md`, new §Agent context composition | to add (4/11 terms present) | The composer's inputs, `just agents install` and its refusal; matters only to whoever changes composition. | P1 | none |
| `just check-fast` … its positional parameters … | 10 | 164 | `just help`; `packages/docs/src/content/docs/reference/justfile-recipes.md` | to add | A recipe's parameters are what `just help` prints. | the shortened line | none |
| The repository also publishes an apm marketplace … | 10 | 184 | `modules/home/ai/plugins/README.md` §First-party agent skill corpus | to add | The marketplace is independent of the Nix configurations; it matters only when working on the plugins. | P1 | none |
| Issue tracking … | 50 | 205 | `modules/home/ai/plugins/README.md` §Corpus orientation | to add | That there is no beads database matters only to someone reaching for `bd`, which then finds nothing. | none | none |

The six pointers added, with their bytes:

- P1 (524 bytes, opening the file, replacing text in today's `10-repository-overview`): Before working in a directory, read its nearest `README.md`; detail this file leaves out lives there: `modules/README.md` for the module tree, evaluators and their measurements, runtime and darwin clone tests, size classes and remote builders; `modules/checks/README.md` for check definitions; `modules/home/ai/README.md` and `modules/home/ai/plugins/README.md` for agent harnesses, skills and the composition of this file; `pkgs/by-name/vanixiets-publish/README.md` for publishing; and the skills each section below names.
- P2 (454 bytes, replacing text in today's `10-repository-overview`): Every check on the gated systems and every runtime test declares a size class beside its definition (`testSizes.checks`, `testSizes.vmTests`), and `checks.<system>.test-size-classes` fails the gate on a missing or misnamed entry, so a new check is not mergeable until its class is declared; how a class is measured, the limits, the weekly run of the enormous tests on Pyrite and the alert rules that watch them are in `modules/README.md` §Size classes.
- P3 (631 bytes, replacing text in today's `15-nix-evaluators`): Where `command -v nix-stock` succeeds and `~/.config/nix-classic/enabled` exists, `nix` is iets' classic mode and `nix-stock` the real Nix: an `iets: falling back to nix` line is not an error; a drvPath from `nix eval` is not written to the store, so take one for a store operation from `nix-stock eval`; anything a host, cluster or release consumes outside the `just` recipes is produced with `nix-stock`; and none of `~/.config/nix-classic/enabled`, `IETS_NIX_FALLBACK` and `IETS_CACHE` is changed without saying so, because that changes what every other agent on the host runs; `modules/README.md` §iets as `nix` has the rest.
- P4 (93 bytes, replacing text in today's `10-repository-overview`): The clone tests and their records are in `modules/README.md` §On-demand darwin clone tests.
- P5 (180 bytes, replacing text in today's `15-nix-evaluators`): A pull request bumping the `iets` input is never enqueued before `just nix eval-identity` has passed at its head and the result is posted on it (`modules/README.md` §Evaluators).
- P6 (222 bytes, replacing text in today's `30-reference-repositories`): Which upstream repositories to read for clan, flake-parts and the dendritic pattern, the CI and Kubernetes layers, and the books behind the domain-modeling skills is listed in `modules/README.md` §Reference repositories.

The five largest pieces leaving: the size-class mechanics, the weekly run and the alert rules (6,841 bytes over two pieces, to `modules/README.md` §Size classes and the `test-sizes.md` reference); iets classic mode (4,966, to `modules/README.md` §iets as `nix`); the evaluator selection, lock mechanics and iets differences (2,083, to `modules/README.md` §Evaluators); the reference-repository lists (1,926, to a new `modules/README.md` §Reference repositories); and the dated run history of four runtime tests (1,789, dropped).

### Rule sentences carried by reading

The term match cannot see a sentence that carries an obligation in plain words, so each moved sentence with one (never, only, do not, must, before merging, run … on or before, is the test to run) is carried by reading it against its destination. Those the destination lacks today:

- "Run it on any change to how a host chooses, bounds, locks or wraps its evaluator, and name the result in the change description." (the evaluator-identity oracle) → `modules/README.md` §Recipes, and checking that iets agrees with stock.
- "`nix-eval-jobs-stock` is the escape hatch for these, and for nothing else." → `modules/README.md` §What iets refuses, which lacks "and for nothing else".
- "A case whose time varies with its own timers is fixed in the test, not given a looser timeout or a larger class." → the declaring-and-measuring subsection of `modules/README.md` §Size classes.
- "`fleet-ingress` … is the test to run for a change to what the collectors filter, route or store." → `modules/README.md` §`fleet-ingress`.

### Cuts that could harm shared state, and their alternatives

- The jj rules stay in the repository file (from `Checkouts of this repository are commonly colocated …` to the lock sentence, less the explanation of `trunk()` and the comment gate's jj detail), and whole in every user-level surface but the `antigravity` profile's `gemini`, whose checkout has no `.jj/`.
- iets classic mode leaves the repository file but for P3, which keeps the rules that reach other agents or hosts (produce what a host consumes with `nix-stock`; never change the classic switches or `IETS_CACHE` silently), the drvPath trap, whose error messages do not name their cause, and the test for whether classic mode is in effect. What leaves is the fallback list and the entry points that already evaluate with stock Nix.
- The evaluator section keeps where many-attribute evaluations and builds may run, magnetite's memory, the Mac rule, that a waiting evaluation is queueing and a second only queues too, and that a difference between evaluators is reported rather than reconciled.
- The `mxptywwq` divergence note stays (481 bytes): without it an agent may try to repair a commit on a parked branch that was kept on purpose.
- `.agents/skills/` shadowing and the tracked `.agents/environment.json` stay; the rest of `.agents/` moves.

## Risks / Trade-offs

- [Risk] A split head and tail drift apart → Mitigation: there is one split, the halves are reviewed as a move, and the check fails when a listed fragment is missing.
- [Risk] Antigravity's or Hermes' cap changes (A680, A683, A687) → Mitigation: the budgets name the cap they rest on in D2, and A680's violation condition is a conversation whose `RULE[...]` label reports truncation.
- [Risk] The 20,000-token budget counts tokens Gemini's way (A681) → Mitigation: the design's sum is about 7,054 by an OpenAI tokenizer and 10,134 at 3 bytes per token.
- [Risk] The repository projection is 203 bytes under its budget and the budget has no margin under Hermes' floor → Mitigation: D9 reports the real size at every composition; Open Questions holds the 19,500 choice.
- [Risk] Moving text to READMEs makes an agent miss a fact it would have used → accepted for the pieces marked `none` or `low`; the contestable ones are listed above with alternatives.
- [Limit] `050`'s `inquiry-case:` sentence sends a top-level session's cases to `$XDG_STATE_HOME/agent-logs/inquiry-cases.md`, which on a sandbox home is on a machine nobody collects from, and an Antigravity environment lives for one conversation; cases recorded there are lost unless a subagent's report carries them to a session whose log is kept.
- [Trade-off] The 38,000-byte budgets on uncapped surfaces block any net growth of the fleet text → raising one is a reviewed one-line change.
- [Risk] Setup's composition adds seconds before the install returns → about 2.6 s measured with warm caches (report, item D), bounded by the 30 s timeout; the first apm run in a fresh home adds an unmeasured part of the 1.9 s the report attributes to first runs.

## Migration Plan

1. Setup composes the repository file (D6). It lands alone: the file it composes is today's, so the first turn gets its first 23,960 bytes, which already hold the queue, publishing and jj rules.
2. The mechanism lands at present sizes (D10): the surfaces, the module's warning, `agent-context-budgets`, D9's check of the written file, `just agents context-sizes` and `.omp/config.yml` (D11). No harness receives a different text.
3. After the test of task 1.5, moved text reaches its destinations (the `to add` rows of the recomputed inventory), with no fragment changed.
4. The repository tier is rewritten and reordered, and its budget falls to 20,000 bytes in the same pull request.
5. The split of `060`, the `gemini` lists and their budget land together; `gemini`'s text changes at the next activation of each home.

Rollback of 1 is the profile table's `repositoryContext` set false; of the others, reverting the pull request, after which the next composition restores the previous text.

## Readers before fragments are edited

Besides the architecture reviewer and the person steering: the session that last changed the agent-context fragments, which makes the `060` cut; and the session that maintains `modules/README.md`'s evaluator and size-class sections, which reviewed the moves into them on 2026-12-06 and whose points are folded in here.

## Open Questions

- For the session that maintains Hermes: does the fleet's Hermes know its models' windows? If not, `hermes` needs a budget of 18,000 and its own selection.
- For the person: `020-session-protocol` misses the `gemini` budget by 673 bytes once everything above it is in; raising that budget to 22,300 (a 7% margin) would take it.
- For the person: the repository budget stays 20,000, with no margin under Hermes' floor, unless 297 more bytes leave the file for a budget of 19,500: the `preferences-nix-development` line (310) or the two username-convention lines (278).
