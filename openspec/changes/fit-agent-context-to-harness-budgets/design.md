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
- Changing a rule of the core, vcs and vcs-jj fragments. Sentences that explain, or that a skill already holds, leave them, because the test of task 1.5 was run with both texts shortened; the rules stay in their own words, and the inventory lists what leaves. The one division, `060` into a head and a tail (D3), moves sentences unchanged.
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
| `gemini` | Antigravity, 24,000 bytes per file | 21,600 | 2,400 (10%) | 21,591 (workstations), 12,037 (the `antigravity` profile) |
| `claude`, `codex`, `droid`, `omp`, `crush`, `opencode`, `pi` | none found | 36,000 | — | 34,885 |
| `hermes` | 20,000 characters, or 6% of the window (A687) | 36,000 | 12,000 under the 48,000 a 200,000-token window gives | 34,885 |
| repository `AGENTS.md` | Antigravity's 24,000 bytes; Hermes' 20,000-character floor | 20,000 | 4,000 (16.7%) under Antigravity; none under Hermes' floor, where one byte over loses about 2,000 characters from the file's middle (A683) | 19,975 (D4) |

- **Choice**: as tabled. A budget with no cap behind it is today's size rounded up, so the text cannot grow without a fragment leaving it or a budget being raised in review. The repository budget is 20,000 whatever Hermes' window turns out to be.
- **Rationale**: the 10% margin on `gemini` absorbs a fragment edit without a second round. The repository budget meets Hermes' floor, since a byte count is never smaller than the character count of the same UTF-8 text, and leaves a sixth of Antigravity's cap for growth that has to be argued for.
- **Alternatives considered**: a `hermes` budget of 18,000 with its own selection, if the fleet's Hermes does not know its models' windows; that is a question for the session that maintains the Hermes setup, not for the repository file.

### D3: A budget is filled with whole fragments, harm first; `060` is the one split

- **Rule**: there are no short forms. A budget is filled first with the fragments that protect shared state or another person's decision, then with the heads of quality fragments, then with tails and whole quality fragments; a whole fragment is left out before a fragment carrying a safety rule is divided, and a version-control fragment is never divided or left out where version control applies. The only division of a fragment is a split into a head and a tail, two ordinary fragments in the same package: sentences move unrewritten, the two halves sum byte for byte to the original apart from the cut, each rule in the head is complete alone, the fragment's owner makes the cut, and it is reviewed as a move. A surface under a budget lists the head; others list both. A further split is made only when a table shows room worth filling or a budget that whole fragments cannot meet.
- **The split now**: `060-communication` holds a safety rule inside a quality fragment: "Silence never adopts a recommendation that is destructive, irreversible, security-sensitive, or spends money — those always require explicit words", which `050` does not cover for spending money or for silence not being consent. Its head is the heading and that sentence together with the one it excepts, "When two or more questions genuinely block progress, … silence on a number means the recommendation stands" (443 bytes); its tail is the rest (5,454, and 5,048 once shortened). Every surface takes the head.
- **`050` keeps its rules whole**: every surface takes it whole, because it holds the one stop list that `120` and the `collaborative-inquiry` skill point to. The sentence glossing the four principles has left it for that skill. If it ever has to shrink further, the `inquiry-case:` sentence goes first; the two opening questions, the sentence licensing a rule's reason over its letter, and the stop list stay together.
- **`gemini`**: the composer's generated-file line (below), `050`, the three vcs fragments, the four jj fragments, `030`, `120`, the head of `060`, and `090`, in that order: 21,591 bytes. Left out whole: `010`, `020`, `040`, `070`, `080`, `100`, `110`, `140` and the tail of `060`. Neither `020` nor `110` fits beside them (they would make 23,115 and 23,274); that a Gemini session on a workstation has no rule on capturing long commands is a known loss. The `antigravity` profile's list also leaves out the jj tier, because its checkout is a plain git clone with no `.jj/` (the report's item D): 12,037 bytes, and its spare bytes stay unspent unless the person asks.
- **`120` is in**: Gemini CLI's main agent delegates to subagents exposed as tools (`docs/core/subagents.md` of `google-gemini/gemini-cli`), and Antigravity documents built-in and custom subagents ([Custom subagents](https://antigravity.google/docs/subagents)), so both dispatch and both receive. Were `120` ever left out of a surface, a brief to a session on that surface would have to carry the contract clause itself, since its receiving half (when to return and ask, proceeding on a stated default, what the report leads with) matters to any session another agent drives.
- **The generated-file line**: with `010` left out, nothing in the file says it is generated, so the composer puts one line first on any surface whose list omits `010`: "This file is generated from the `agent-context-*` fragments of the vanixiets repository; an edit here is overwritten at the next home activation." (147 bytes with its blank line). This is composer output, like apm's header on the repository file, not a fragment.
- **Order elsewhere**: unbudgeted surfaces keep today's order, with the head of `060` before its tail. `--full` composition puts the repository tier first and then every user-level fragment in this harm-first order: `gemini`'s list, then the rest.
- **Rationale**: the core tier alone is 24,636 bytes, so the whole set cannot fit 21,600. Version control and the stop list are where a missing rule harms another session; `020`, `080` and `110` cost quality when missing, and an agent reaches what they point to through the skills catalogue.
- **Alternatives considered**: short forms beside their long forms (two texts of one rule to keep true); `jj/020` shortened (a version-control fragment); dropping `120` to fit `020` (both harnesses dispatch); for a future case where whole fragments cannot fit, splitting a fragment into a head carrying its rules and a tail carrying detail and reasons, which is the mechanism above and is not needed beyond `060` now.

### D4: The repository file keeps what an agent needs before it knows to look

- **Choice**: the repository tier keeps what the repository is, its layout and where the rest lives; the commands; the rules whose breach harms others (the queue and `just publish`, the jj join, the lock and `CLAN_NO_COMMIT`, running hooks on one's own paths, live steps on a person's Mac, where runtime tests and many-attribute evaluations and builds may run, the Mac evaluation rule); and the conventions an edit in `modules/` needs first. The rest moves as the inventory below lists, and the pointers listed after it are added, the README-first rule opening the file. The fragments are reordered so that what is cut first matters least: the README-first rule, then overview and layout; then the shared-state rules (version control, jj, Mac live steps, runtime-test hosts, evaluation and build locks, the iets classic pointer); then building and checking; then fleet conventions; then skills and issue tracking; then composition and tracked exceptions; and the reference-repository lookup last.
- **Rationale**: an agent that knows to look can open `modules/README.md`; what it cannot open is a rule it does not know exists. The rule that sends it there, read the nearest `README.md` before working in a directory, is in `core/020-session-protocol`, which `gemini` leaves out, so the file states it as the repository file's first sentence and every harness that reads the file gets it. Most of what moves is already in its destination: `modules/README.md` §Evaluators, its subsection §iets as `nix` for an opted-in user, and §Size classes hold most of the moved terms, so much of the move is deletion from the fragments; §Size classes and the iets subsection are split into subsections (declaring and measuring a class, the gate, the weekly run, the alert rules; detection, what evaluates in iets, the traps, the switches) so each pointer names the part an agent needs.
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

- **Choice**: `just agents context-sizes` evaluates `flake.lib.agentContext` and prints, for each surface and profile variant and for the repository tier, each fragment's bytes after frontmatter, the total and the budget; the check's log prints the same table. The inventory below is a snapshot of the commit the text moves from, computed by looking up each sentence that leaves in the new text and in every README, page and module, and by reading the destination of each one not found word for word; it is not kept current.
- **Rationale**: hand-written counts of this content have drifted before (`50-ai-agent-and-skills-architecture` says so of the skill count).

### D8: Tokens are estimated with an OpenAI tokenizer, and the sum stays near a third of the budget

- **Choice**: tokens were counted with `tiktoken` (`o200k_base`, with `cl100k_base` within 0.2%); Gemini's tokenizer was not available, so these counts stand in for it and the margin below is meant to cover the difference.
- **Figures**: today the whole files are 7,882 (user-level, 4.79 bytes per token) and 12,912 tokens (repository, 4.09), 20,794 together, over the 20,000-token budget of A681; what Antigravity keeps after its cut, 23,946 and 23,960 bytes, is about 5,000 and 5,860 tokens. As projected that day, the `antigravity` profile's `GEMINI.md` (10,605 bytes) and `AGENTS.md` (19,797 projected) come to about 2,214 and 4,840 tokens, 7,054 together; at a pessimistic 3 bytes per token they would be 10,134.

### D9: The composer checks the size it wrote

- **Choice**: `apm-context-compile` compares the byte count of the `AGENTS.md` it wrote with `flake.lib.agentContext.repository.budget`, built into its script, and when it is larger prints a warning naming both numbers and exits non-zero after writing; the dev shell's hook reports that as it reports the composer's other failures, and setup's marker line records the size and the budget. A `--full` composition has no budget and prints its size.
- **Rationale**: the check of D5 guards landing on the sources, but its overhead model has only 25 bytes of margin; the composer is the one place that sees the real file, so a change of apm's header or footer shows there first.
- **Alternatives considered**: the check alone (an apm update that lengthens the overhead lands unseen); failing composition without writing (an agent would lose the whole file over a few bytes).

### D10: The mechanism lands before any text moves

- **Choice**: the first landing gives every surface the whole list of fragments and a budget just above its size at the commit it lands on, rounded up to the next 1,000 bytes with at least 400 to spare (41,000 for each user-level surface and 58,000 for the repository's `AGENTS.md` by today's measurement), together with the check, the composer's warning and the size report. The budgets of D2, the `gemini` lists, the split of `060` and the shortened repository tier land after it, once the person has seen whether agents still have the text they need (task 1.5).
- **Rationale**: the mechanism is safe to land by itself, because no harness receives a different text, and it stops the growth that made this design's figures old within weeks. Moving text is the part that can take a rule away from an agent, so it waits for evidence.
- **Raising a budget**: the commit that raises one says what was added and why every session must load it, rather than a README or a skill holding it. Two pull requests that each fit can exceed a budget together; the second then fails in the queue, which is correct, and the check's message names the place to look.
- **Measured on 2026-12-23** at main's `bb7c22f65ffc`, the lines on secrets and on stopping processes included (fragments after frontmatter): the user-level text is 40,568 bytes, 2,777 more than on 2026-12-06, in `030`, `050`, `060`, `100`, `110` and `120`; the repository's fragments are 55,912 bytes, 4,311 more, in `10`, `15`, `16` and `60`, and the composed file is 57,067. The 38,000 bytes D2 then gave the uncapped surfaces were therefore already exceeded, and their budget stayed 41,000 until text left them; at 34,885 bytes it is 36,000, by the same rounding. The `gemini` list of D3 comes to about 21,120 bytes, still under 21,600, and to about 11,570 for the `antigravity` profile. The inventory below is taken from the same fragments, which had not changed when the text moved (task 1.6).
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

Bytes are as composed, each fragment followed by the newline that joins it to the next; the last fragment's is not in the totals.
"Before" is main on 2026-12-23, with `060` split.

| fragment | bytes before | bytes now | claude, codex, droid, omp, crush, opencode, pi, hermes | gemini (workstation profiles) | gemini (antigravity profile) |
|---|---|---|---|---|---|
| composer's generated-file line (D3) | | 147 | — | yes | yes |
| `core/010-context-composition` | 610 | 431 | yes | — | — |
| `core/020-session-protocol` | 2,114 | 1,524 | yes | — | — |
| `core/030-development-guidelines` | 1,589 | 1,246 | yes | yes | yes |
| `core/040-temporal-provenance-awareness` | 767 | 578 | yes | — | — |
| `core/050-operating-principles` | 3,928 | 3,611 | yes | yes | yes |
| `core/060-communication-head` | 443 | 517 | yes | yes | yes |
| `core/060-communication-tail` | 5,454 | 5,048 | yes | — | — |
| `core/070-compositional-architecture-and-type-discipline` | 2,006 | 830 | yes | — | — |
| `core/080-code-comments` | 1,943 | 1,279 | yes | — | — |
| `core/090-scope-discipline` | 616 | 616 | yes | yes | yes |
| `core/100-orchestrator-mode` | 1,363 | 1,363 | yes | — | — |
| `core/110-long-running-commands` | 3,040 | 1,683 | yes | — | — |
| `core/120-subagent-dispatch-contract` | 2,836 | 2,859 | yes | yes | yes |
| `core/140-agent-teams` | 705 | 705 | yes | — | — |
| `vcs/010-dispatch-unit-and-version-control-mode` | 602 | 602 | yes | yes | yes |
| `vcs/020-commit-behavior-override` | 602 | 602 | yes | yes | yes |
| `vcs/030-stacked-landing-protocol` | 2,397 | 1,838 | yes | yes | yes |
| `jj/010-dispatch-protocol-jj-mode` | 387 | 387 | yes | yes | — |
| `jj/020-making-changes-in-jj-managed-or-colocated-repos` | 6,157 | 6,157 | yes | yes | — |
| `jj/030-working-copy-hazards` | 648 | 648 | yes | yes | — |
| `jj/040-worktree-interop-and-external-frameworks` | 2,362 | 2,362 | yes | yes | — |
| total | 40,568 | | 34,885 | 21,591 | 12,037 |

### What the shortened text gained

Three additions came after the cuts.
A question to a person must be understandable alone, saying how things stand, what is asked and what a yes and a no change, where the text said "one line each", because readers without the context lacked those facts.
`070` names the skill that states the ideal its patterns converge on.
The sentence "A term the reader cannot look up …" is marked for omp's subagents, whose drafts reach people too.

### What leaves the user-level text

5,856 bytes leave, about a seventh of the text.
No line that protects shared work, secrets or other people's processes is among them, and no line that omp's subagents are given.

| fragment | sentences | where they stand now | how |
|---|---|---|---|
| `010` | To change what it says, edit the fragment … | `modules/home/ai/plugins/README.md` §Agent context composition; the list in `modules/lib/agent-context.nix` | in other words |
| `020` | … resolve the org first, then route by authorship — … | skill `dependency-source-acquisition` | in other words; the sentence keeps its first half |
| `020` | We keep no separate agent-facing documentation …; a stub existing only for agents … | skill `preferences-documentation` | in other words; the prohibition stays |
| `030` | Every other skill in this corpus is discoverable …; For the topical clustering … | `modules/home/ai/plugins/README.md` §Corpus orientation | the clusters; that no hand-written list is kept is told there as history |
| `040` | Assess recency through git history, never filesystem mtime … | skill `preferences-documentation` §Temporal provenance | in other words |
| `050` | Four principles stand behind these … | skill `collaborative-inquiry` | in other words; the sentence on when to write `inquiry-case:` stays and names the skill |
| `060` | This governs chat and written output; … | skill `preferences-prose-clarity` | that it covers chat and artifacts; the pointer to a rewriting skill is dropped |
| `060` | The questions are printed in the response. | — | dropped |
| `060` | The fault is the curse of knowledge … | skill `preferences-prose-clarity` | in other words, but for the clause on when a reference code passes, which is dropped |
| `070` | … without losing sight of the fact that the ideal … | skill `preferences-theoretical-foundations` | word for word |
| `070` | That ideal is approached asymptotically …, by keeping a type-checkable Lean specification beside the implementation … | skill `preferences-theoretical-foundations` word for word; skill `spec-anchored-architecture` holds the rule | an agent now meets this rule only when it opens one of them |
| `070` | Closing that gap leaves open whether the specification was the right one … | skills `preferences-requirements-engineering`, `satisfaction-argument-audit` | in other words; "Never claim a guarantee end to end" stays and names a gap between specification and intent |
| `070` | That ideal governs direction of travel … | skill `preferences-theoretical-foundations` | word for word |
| `080` | If our own code needs a comment to explain surprising behaviour …; This holds for docstrings … | skill `preferences-style-and-conventions` §Code comments | in other words |
| `080` | Beyond that, only licence headers … | skills `preferences-documentation`, `preferences-comment-cleanup` | in other words |
| `080` | Its git hook judges a git commit's staged comments … | `pkgs/by-name/comment-gate/README.md` | in other words |
| `110` | Every new file under `logs/` … | skill `preferences-style-and-conventions` §Log capture and scratch output | in other words |
| `110` | A test's size class says two things … to the sentence on timeouts; A test larger than its purpose … | skill `preferences-nix-checks-architecture` §Test sizes and `references/test-sizes.md` | in other words; a sentence naming that skill and the notice before a run over 5 minutes stay |
| `110` | A repository that enforces classes says how in its own context … | — | dropped |
| `vcs/030` | A note on the two context tiers … | `modules/home/ai/plugins/README.md` §Agent context composition | word for word but for its first sentence, which introduced the other two |

The tested text also left out "Recovery for the destructive class is top-level `jj undo`; there is no `jj op undo`." from `jj/030`; it stays, because it protects shared work.

Two references in the middle of a sentence pointed at fragments that `gemini` leaves out, and now stand on their own: in `050`, who is asked about ambiguity in the task (it named the session protocol), and in `120`, that what a subagent publishes carries no coordination label (it named the rule on outward-facing writing).

### Repository fragments

Every sentence not listed below is kept word for word, or shortened where the table's last column quotes it.
The text is the one the test of task 1.5 used, with two differences: seven rules that it left out are back, because their breach does harm nobody sees, and eight lines that only describe the tree left to make room, because the test showed that agents find those by looking.
The seven: `IETS_CACHE` is not set in a profile, recipe or environment file; neither `.claude/` nor `.factory/` is ignored; which runtime test is for which change; the evaluator oracle is run on any change to how a host chooses its evaluator; the activation recipes are not bypassed by hand; `nix-build-locked` may give up with status 75; and an unexpected rebuild of something CI built is reported.

| fragment before | bytes | leaving |
|---|---|---|
| `10-repository-overview.instructions.md` | 24,964 | 17,255 |
| `15-nix-evaluators.instructions.md` | 8,919 | 7,266 |
| `16-nix-classic.instructions.md` | 5,047 | 5,040 |
| `20-file-provenance.instructions.md` | 2,576 | 2,443 |
| `30-reference-repositories.instructions.md` | 5,181 | 4,325 |
| `40-fleet-and-user-conventions.instructions.md` | 2,809 | 1,238 |
| `50-ai-agent-and-skills-architecture.instructions.md` | 3,814 | 3,360 |
| `60-agent-context-composition.instructions.md` | 2,586 | 2,046 |
| composer's header, source comments and footer | 1,171 | |
| composed `AGENTS.md` | 57,067 | 42,973 |

| fragment after | bytes | from |
|---|---|---|
| `10-repository-overview.instructions.md` | 1,999 | 10, 20 |
| `20-shared-state.instructions.md` | 9,552 | 10, 15, 16 |
| `30-building-and-checking.instructions.md` | 2,486 | 10, 15 |
| `40-fleet-and-user-conventions.instructions.md` | 1,942 | 40 |
| `50-skills-and-issue-tracking.instructions.md` | 547 | 50 |
| `60-agent-context-composition.instructions.md` | 1,381 | 60, 20 |
| `70-reference-repositories.instructions.md` | 1,002 | 30 |
| composer's header, source comments and footer | 1,066 | |
| composed `AGENTS.md` | 19,975 | |

A sentence that is shortened counts whole among the bytes leaving, and its short form among the bytes after.
The file is 25 bytes under its budget, so an added sentence needs one to leave.
Open Questions holds the choice of a smaller budget.

### What leaves the repository file

Every sentence of the eight fragments that is not in the seven new ones word for word, grouped by where it stands now: 42,973 bytes at main on 2026-12-23.
"Already there" means the destination said it before this change.

| from the line opening | fragment | bytes | where it stands now | how | left behind |
|---|---|---|---|---|---|
| Hosts are composed from named aspects over … | 10 | 275 | `modules/README.md` §The unit | in other words | the README pointer that opens the file |
| The repository also publishes an [apm](https://github.com/microsoft/apm) … | 10 | 184 | `modules/home/ai/plugins/README.md` §First-party agent skill corpus | in other words | none |
| `pkgs/disabled/` holds derivations parked … | 10 | 140 | `pkgs/disabled/README.md` | in other words, already there | none |
| `just check-fast` runs the same check set … | 10 | 295 | `just help`; the docs page `reference/justfile-recipes.md` | the parameters in other words, already there | "`just help` gives its parameters" |
| Either way it evaluates with the evaluating … | 10 | 387 | `modules/README.md` §Evaluators | word for word and in other words | the line that a waiting evaluation is queueing |
| Many, particularly those built through `mkStructuralCheck` … | 10 | 358 | `modules/checks/README.md` §What every check here carries | word for word | "Check definitions live under `modules/checks/`" |
| Two invariants carry most of that cost, … | 10 | 270 | skill `preferences-nix-checks-architecture` §Key-set strictness, §System gating | in other words, already there | the sentence naming the skill |
| A lock bump, of `iets`, `nixpkgs` or any … | 10 | 1,317 | `modules/README.md` §Validating a lock bump | word for word but for section references | two sentences: a bump built green may be enqueued unread, and an expensive run needs a reason found in the diff |
| §Evaluators names the parts of an `iets` … | 10 | 87 | — | dropped: a pointer inside the old file | none |
| Every pull request still evaluates each … | 10 | 315 | `modules/README.md` §On-demand VM tests | in other words; that the gate's failure names the error is added | the size-class sentence |
| `nix build --store ssh-ng://pyrite… --builders ''` … | 10 | 270 | `modules/README.md` §On-demand VM tests | the evidence is cited from `openspec/changes/declare-test-size-classes/tasks.md` task 1.6; the log's name and quoted line are dropped | the prohibition with its cause |
| A passing darwin clone test may stand in … | 10 | 117 | — | kept, ending in a pointer to the README section | the whole rule |
| The clone-test framework exists (`modules/README.md` … | 10 | 553 | `modules/README.md` §On-demand darwin clone tests | in other words, already there | the pointer in the rule on people's Macs |
| The test size classes of the fleet-wide … | 10 | 2,322 | `modules/README.md` §Size classes, Declaring and measuring a class | word for word; the first sentence loses its reference to the user-level text | the size-class sentence |
| `fleet-ingress` is medium (its script measured … | 10 | 451 | `modules/README.md` §`fleet-ingress` | the rule on when to run it is carried; the run times of 2026-11-24 and before (189.37 s, 216.61 to 280.74 s, one 300 s timeout) are dropped, as no class rests on them; the later ones are there | which change the test is for |
| `devloop-ingest` is medium (247.33 s of … | 10 | 803 | `modules/README.md` §`devloop-ingest`, §`greptimedb-pipeline` | in other words, already there | which change `devloop-ingest` is for |
| An enormous test never gates a pull request: … | 10 | 1,179 | `modules/README.md` §Size classes, The weekly run | word for word | that the two enormous tests run weekly on Pyrite and any other run is announced |
| Each runtime test declares its class in … | 10 | 1,208 | `modules/README.md` §Size classes, Declaring and measuring a class | word for word and in other words | the size-class sentence |
| `checks.x86_64-linux.test-size-classes` … | 10 | 938 | `modules/README.md` §Size classes, The gate | word for word | that a new check is not mergeable until its class is declared |
| Two fleet-alert rules of severity `info` … | 10 | 1,151 | `modules/README.md` §Size classes, The alert rules | in other words, already there but for the first sentence | none |
| A runtime test's cost drift and an enormous … | 10 | 851 | `modules/README.md` §Size classes, The weekly run | word for word | none |
| The `preferences-nix-checks-architecture` … | 10 | 170 | `modules/README.md` §Size classes, Declaring and measuring a class | word for word | none |
| Documentation has its own lane under `packages/docs`, … | 10 | 194 | `packages/docs/README.md` §Code quality | in other words | none |
| Landing runs through gitea-mq at https://mq.scientistexperience.net, … | 10 | 385 | docs page `about/contributing/ci-cd-setup.md` | word for word | the address of the queue |
| Agents publish a jj change as a trunk-based … | 10 | 800 | `pkgs/by-name/vanixiets-publish/README.md` | in other words, already there; that commit bodies stay wrapped is added | the `just publish` sentence, shorter |
| `gh-queue-open-prs` evaluates every open … | 10 | 169 | docs page `about/contributing/ci-cd-setup.md` §Landing | word for word | none |
| The emergency switch is `attribute = "checks.x86_64-linux"` … | 10 | 176 | `nixbot.toml`, beside the setting | in other words, already there | none |
| `checks.x86_64-linux.nixbot-wiring` keeps … | 10 | 120 | docs page `about/contributing/ci-cd-setup.md` | word for word | none |
| `nixbot-logs` (`modules/home/tools/commands/dev/nixbot-logs.nix`, … | 10 | 304 | docs page `development/operations/fleet-observability.md` §Reading nixbot's logs | word for word | none |
| The home-manager jj configuration (`modules/home/development/jujutsu.nix`) … | 10 | 297 | `modules/home/development/jujutsu.nix`, a comment on `trunk` | in other words | the sentence with the fix |
| In a jj checkout with nothing staged in … | 10 | 392 | new `pkgs/by-name/comment-gate/README.md` | word for word | the sentences on `prek run --files` and `just comment-gate` |
| Two evaluators answer to `nix-eval-jobs` … | 15 | 1,481 | `modules/README.md` §Evaluators | in other words but for the two sentences on which evaluator a host has | the sentence that names the section |
| iets differs from stock in ways an agent … | 15 | 1,008 | `modules/README.md` §What iets refuses, and where it differs from stock | word for word and in other words | the pointer to §Evaluators |
| On magnetite a many-attribute evaluation … | 15 | 192 | `modules/README.md` §Evaluators | word for word | the figures, without the incident of 2026-11-27 |
| It runs one build at a time and starts none … | 15 | 407 | `modules/README.md` §The build lock | in other words, already there | the rule to build through `nix-build-locked`, and that it may wait and exit 75 |
| Plan memory from these peaks, measured on … | 15 | 409 | `modules/README.md` §Planning and recording an evaluation | word for word | none |
| The pattern is anchored to the program name … | 15 | 230 | `modules/README.md` §Evaluators | word for word | the anchored pattern itself |
| `just nix eval-identity [systems] [rev] [workers] [evaluators]` … | 15 | 816 | `modules/README.md` §Recipes, and checking that iets agrees with stock | word for word and in other words | the rule on a difference between evaluators, and to run it on a change to how a host chooses its evaluator |
| A bump of the `iets` flake input is merged … | 15 | 1,787 | `modules/README.md` §Validating a lock bump | word for word but for one section reference | that the diff is read, and the oracle passes, before the first deploy or activation |
| An evaluation-cost number is evidence only … | 15 | 864 | `modules/README.md` §Planning and recording an evaluation | word for word | that evaluation cost is not measured on magnetite |
| `nix` as iets classic mode … | 16 | 813 | `modules/README.md` §iets as `nix`, Detecting it | word for word and in other words | the test for whether classic mode is in effect |
| `nix eval`, `nix build`, `nix develop` and … | 16 | 861 | `modules/README.md` §iets as `nix`, What evaluates in iets | word for word | that the fallback line is not an error |
| `nix eval` and `nix derivation show` in … | 16 | 2,030 | `modules/README.md` §iets as `nix`, The traps | word for word | the drvPath trap; `nix-stock` for what a host, cluster or release consumes; no hand-made activation; an unexpected rebuild is reported |
| `rm ~/.config/nix-classic/enabled` turns … | 16 | 801 | `modules/README.md` §iets as `nix`, The switches | word for word | that no switch is changed without saying so, and that `IETS_CACHE` is not set |
| `just nix eval-identity` also runs `apps/nix-classic-identity`, … | 16 | 535 | `modules/README.md` §iets as `nix` | in other words | none |
| Generated agent context files … | 20 | 1,238 | `modules/home/ai/plugins/README.md` §Agent context composition | word for word; "never hand-edit" in other words | that the two files are generated, ignored and overwritten, and that `.claude/` and `.factory/` are not ignored |
| Deliberately tracked exceptions … | 20 | 270 | — | kept in the layout section in other words | that the archive is tracked, and why the ignore rule is anchored |
| `terraform/.terraform/`, `terraform/.terraform.lock.hcl`, … | 20 | 465 | new `terraform/README.md` | word for word | none |
| `.agents/` holds generated state: the composition … | 20 | 470 | `modules/home/ai/plugins/README.md` §Agent context composition | word for word; the other two sentences are kept, reworded | `environment.json`, and why `.agents/skills/` should not exist |
| Magnetite, pyrite and stibnite do: their … | 30 | 1,562 | skill `dependency-source-acquisition`; `ghq-sync --help`; `modules/README.md` §Reference repositories | in other words; the last has which hosts share a tree and where `ghq-sync` is built | the lookup and hydration rules |
| For clan orchestration, secrets, and networking: … | 30 | 1,926 | `modules/README.md` §Reference repositories | word for word | a pointer to the section |
| Domain modeling sources … | 30 | 837 | `modules/README.md` §Reference repositories, Domain modeling sources | word for word | the same pointer |
| Every account on every host has `fastfetch` … | 40 | 417 | `modules/README.md` §Shared CLI capabilities | in other words and word for word | none |
| This file intentionally does not reproduce … | 40 | 144 | — | dropped: it explained an absence in the old file | the sentences naming the inventory's sources |
| The `structure-aspect-parts` check fails … | 40 | 242 | `modules/README.md` §Where an addition goes | word for word | the sentence naming that section |
| Skills architecture … | 50 | 1,415 | `modules/home/ai/plugins/README.md` §First-party agent skill corpus, §Delivery pipeline | in other words, mostly there; the apm version floor word for word | where a skill is edited, and that the delivered copy is read-only |
| `modules/home/ai/` also holds per-harness … | 50 | 939 | `modules/home/ai/README.md` §Review, cloud sessions and past sessions | word for word; the first sentence was already there | none |
| Instructions packages are a separate primitive … | 50 | 464 | `modules/home/ai/plugins/README.md` §Agent context composition | in other words | none |
| Issue tracking … | 50 | 488 | `modules/home/ai/plugins/README.md`, beside the retired `issues-beads-*` family | word for word | "Issue tracking for this repository runs through Linear and OpenSpec" |
| The generated file carries a source comment … | 60 | 2,046 | `modules/home/ai/plugins/README.md` §Agent context composition | word for word | where the text is edited and when it is recomposed |
| Documentation lives in two places … | 10 | 396 | `packages/docs/README.md` §Documentation structure | in other words | none |
| Clan handles multi-machine provisioning … | 10 | 183 | the root `README.md` | in part; the names of the tools are also in `modules/README.md` | none |
| `machines/` holds one directory … | 10 | 51 | — | dropped: the tree shows it | none |
| `checks.gitleaks` scans the whole flake source tree … | 10 | 147 | `modules/checks/README.md` | in other words | none |
| Builds have their own lock … | 15 | 72 | — | kept; a clause on waiting and exit status 75 is added | the whole rule |
| Cloud machines are declared through terranix … | 40 | 92 | `modules/README.md`, the list of directories | in other words | `modules/terranix/` is named in the next sentence |
| Each machine carries an `enabled` boolean … | 40 | 343 | — | kept, naming cloud machines | the whole sentence |
| Agent skills are packaged as apm marketplace plugins. | 50 | 54 | `modules/home/ai/plugins/README.md` §First-party agent skill corpus | in other words | none |

Lost altogether are only what the column "how" calls dropped: two pointers between sections of the old file, the name and one line of a log, the `fleet-ingress` run times of 2026-11-24, a sentence on why the file held no host table, the line that `machines/` holds one directory per machine, and the old headings.

### The pointers and short forms in the repository file

- The file opens: "Before working in a directory, read its nearest `README.md`; detail this file leaves out lives there", followed by which README holds what.
- On size classes: that every check on the gated systems and every runtime test declares one beside its definition, that the gate fails without it, and that limits, measuring, the weekly run and the alert rules are in `modules/README.md` §Size classes.
- On evaluators: that a host's memory decides which it has, and that `modules/README.md` §Evaluators has the table, the test for which one runs and what iets refuses.
- On classic mode: when `nix` is iets, that the fallback line is not an error, the drvPath trap, that what a host, cluster or release consumes is produced with `nix-stock`, that no switch is changed without saying so, and that `modules/README.md` §iets as `nix` for an opted-in user has the rest.
- On lock bumps: that a green bump may be enqueued unread, that an expensive run needs a reason found in the diff, and that a new `iets` is read, and where its diff touches what decides a derivation passes `just nix eval-identity`, before the first deploy or activation that carries it (`modules/README.md` §Validating a lock bump).
- On clone tests and on reference repositories: the section of `modules/README.md` that has them.

### Rule sentences carried by reading

The term match cannot see a sentence that carries an obligation in plain words, so each moved sentence with one (never, only, do not, must, before merging, run … on or before, is the test to run) is carried by reading it against its destination. Those the destination lacked before this change, each now there:

- "Run it on any change to how a host chooses, bounds, locks or wraps its evaluator, and name the result in the change description." (the evaluator-identity oracle) → `modules/README.md` §Recipes, and checking that iets agrees with stock.
- "`nix-eval-jobs-stock` is the escape hatch for these, and for nothing else." → `modules/README.md` §What iets refuses, which lacked "and for nothing else".
- "A case whose time varies with its own timers is fixed in the test, not given a looser timeout or a larger class." → the declaring-and-measuring subsection of `modules/README.md` §Size classes.
- "`fleet-ingress` … is the test to run for a change to what the collectors filter, route or store." → `modules/README.md` §`fleet-ingress`.

### Cuts that could harm shared state, and their alternatives

- The jj rules stay in the repository file (from `Checkouts of this repository are commonly colocated …` to the lock sentence, less the explanation of `trunk()` and the comment gate's jj detail), and whole in every user-level surface but the `antigravity` profile's `gemini`, whose checkout has no `.jj/`.
- iets classic mode leaves the repository file but for one paragraph, which keeps the rules that reach other agents or hosts (produce what a host consumes with `nix-stock`; never change the classic switches silently; never set `IETS_CACHE` in a shared file; never activate a hand-made build), the drvPath trap, whose error messages do not name their cause, and the test for whether classic mode is in effect. What leaves is the fallback list and the entry points that already evaluate with stock Nix.
- The evaluator section keeps where many-attribute evaluations and builds may run, magnetite's memory, the Mac rule, that a waiting evaluation is queueing and a second only queues too, and that a difference between evaluators is reported rather than reconciled.
- The `mxptywwq` divergence note stays (481 bytes): without it an agent may try to repair a commit on a parked branch that was kept on purpose.
- `.agents/skills/` shadowing and the tracked `.agents/environment.json` stay; the rest of `.agents/` moves.

## Risks / Trade-offs

- [Risk] A split head and tail drift apart → Mitigation: there is one split, the halves are reviewed as a move, and the check fails when a listed fragment is missing.
- [Risk] Antigravity's or Hermes' cap changes (A680, A683, A687) → Mitigation: the budgets name the cap they rest on in D2, and A680's violation condition is a conversation whose `RULE[...]` label reports truncation.
- [Risk] The 20,000-token budget counts tokens Gemini's way (A681) → Mitigation: the design's sum is about 7,054 by an OpenAI tokenizer and 10,134 at 3 bytes per token.
- [Risk] The repository file is 25 bytes under its budget and the budget has no margin under Hermes' floor → Mitigation: D9 reports the real size at every composition; Open Questions holds the 19,500 choice.
- [Risk] Moving text to READMEs makes an agent miss a fact it would have used → accepted, on the evidence of task 1.5; a passage that real work turns out to miss goes back, and the cuts nearest to shared state are listed above.
- [Limit] `050`'s `inquiry-case:` sentence sends a top-level session's cases to `$XDG_STATE_HOME/agent-logs/inquiry-cases.md`, which on a sandbox home is on a machine nobody collects from, and an Antigravity environment lives for one conversation; cases recorded there are lost unless a subagent's report carries them to a session whose log is kept.
- [Trade-off] The 36,000-byte budgets on uncapped surfaces block any net growth of the fleet text → raising one is a reviewed one-line change.
- [Risk] Setup's composition adds seconds before the install returns → about 2.6 s measured with warm caches (report, item D), bounded by the 30 s timeout; the first apm run in a fresh home adds an unmeasured part of the 1.9 s the report attributes to first runs.

## Migration Plan

1. Setup composes the repository file (D6). It lands alone: the file it composes is today's, so the first turn gets its first 23,960 bytes, which already hold the queue, publishing and jj rules.
2. The mechanism lands at present sizes (D10): the surfaces, the module's warning, `agent-context-budgets`, D9's check of the written file, `just agents context-sizes` and `.omp/config.yml` (D11). No harness receives a different text.
3. After the test of task 1.5, moved text reaches its destinations (the recomputed inventory), with no fragment changed.
4. The repository tier is rewritten and reordered, and its budget falls to 20,000 bytes in the same pull request.
5. The split of `060`, the `gemini` lists and their budget land together; `gemini`'s text changes at the next activation of each home.

Rollback of 1 is the profile table's `repositoryContext` set false; of the others, reverting the pull request, after which the next composition restores the previous text.

## Readers before fragments are edited

Besides the architecture reviewer and the person steering: the session that last changed the agent-context fragments, which makes the `060` cut; and the session that maintains `modules/README.md`'s evaluator and size-class sections, which reviewed the moves into them on 2026-12-06 and whose points are folded in here.

## Open Questions

- For the session that maintains Hermes: does the fleet's Hermes know its models' windows? If not, `hermes` needs a budget of 18,000 and its own selection.
- For the person: `020-session-protocol` misses the `gemini` budget by 1,515 bytes and `110-long-running-commands` by 1,674; a budget of 23,300 would take either one and leave a 3% margin.
- For the person: the repository budget stays 20,000, with no margin under Hermes' floor, unless 475 more bytes leave the file for a budget of 19,500: the `preferences-nix-development` line (310) and the two username-convention lines (278) would do it.
