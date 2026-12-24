---
name: preferences-style-and-conventions
description: Style and formatting conventions for code, documentation, naming, and file organization. Load when reviewing style consistency or setting up new files.
---

# Style and Conventions

## Markdown and text formatting

- Write one sentence per line in markdown, text, and documentation files in a repository; text sent to a forge or tracker follows "Forge and tracker text" below.
- Prefer prose over bullet lists when explaining concepts or providing narrative flow. Reserve bulleted lists for genuinely discrete items or enumerations, not for breaking up what should be continuous explanation.
- Keep section header nesting shallow. Avoid deeply nested subsections (###, ####) when flatter structure with clear prose transitions would be more readable. Most documents should rarely need headers beyond three levels.
- Use bold text (`**`) sparingly, primarily for critical emphasis within sentences. Avoid bolding section labels, definitions, or key terms when plain text suffices. Prefer italic (`*`) for subtle emphasis.
- Avoid using emojis in code, comments, documentation, markdown files, etc unless explicitly requested to do so.
- For documentation-specific markdown conventions (frontmatter titles, header levels), see "Markdown formatting conventions" in `preferences-documentation`.

## Forge and tracker text

Text sent to a forge or tracker is never hard-wrapped: pull-request and issue titles and bodies, review and issue comments, and Linear descriptions and comments.
Each paragraph is one line and each list item is one line, because GitHub renders every newline in those bodies as a line break, so wrapped text shows ragged on the web and in notification e-mails.
One sentence per line applies to markdown files in a repository, not to these bodies.
Code blocks, tables and preformatted output keep their line breaks.
Commit messages keep git's convention, a subject of at most 72 characters and a body wrapped at 72 columns, because git and terminals display them; a publish script may reflow commit bodies into pull-request bodies, but where a pull request is opened by a tool that copies commit bodies verbatim, such as `mergify stack push`, write that commit's body one paragraph per line.

Nothing that lands on GitHub cites an issue, pull request or discussion of another GitHub repository by number or link: neither `owner/repo#123` nor `owner/repo!123`, nor `https://github.com/<owner>/<repo>/issues/<n>` (or `/pull/`, `/discussions/`) under any host prefix, `www.github.com` and `redirect.github.com` included.
This covers pull-request and issue titles and bodies and review and issue comments; commit messages are covered by the stricter bullet in `preferences-git-version-control` §Commit formatting, which bans every issue and pull-request reference.
GitHub turns each such mention into a cross-reference event on the other repository's issue, a backlink we cannot manage, which notifies that issue's participants.
Describe the upstream issue in words instead, by its title or what it says, or name the repository without a number, and put the full reference in the Linear issue: Linear descriptions and comments may and should cite other repositories.
The repository's own issues and pull requests (`#123`) may be cited in pull-request and issue bodies and comments.
Files committed to a repository are not mentions, because GitHub creates no autolinked references from file contents, so docs, code comments and READMEs are outside this rule.

## Terms the reader can resolve

Before sending text to a person or another agent, check each term against what that reader can look up: in the repository, in a system they can open, or in a definition given in the same text or exchange.
Replace any other term by what it stands for.

Commit messages, pull requests, issues, code comments, documentation and messages shown to users are read later by someone who was not there, so labels invented to coordinate the work stay out of them: stage, wave or task numbers, codes such as Q1 or D3, agent and session names, "the operator", "the plan", and jj change ids of unpublished work.
State what holds now and the reason, not who decided it or when.
An OpenSpec change's own files, ADRs and other decision records may keep both the labels and the record of the decision.

## Naming and case conventions

- Prefer lowercase except when replicating code conventions like PascalCase or camelCase, in acronyms, or in proper nouns.
- Do prefer to capitalize the first letter of the first word and use Chicago Manual sentence-style capitalization for
    - complete sentences that end with punctuation marks
    - markdown file title frontmatter, section headings, and any level of subsection heading
- Do not use uppercase words for emphasis or notification purposes like "IMPORTANT", "URGENT", "WARNING", etc except in relevant situations like error handling, logging, or quoting usage by other sources.
- Do not name files with all uppercase letters. Use lowercase kebab-case specifically for markdown filenames or if there is no specific convention for the programming language or filetype (e.g. python uses snake_case).

## Factual commentary

Avoid presumptive, negatively judgmental, or editorializing language in code comments, documentation, and commit messages.
State what code does, not speculative narratives about why.

- Do not speculate about causes, motivations, or intent when you only observed an effect.
- Do not attribute habits or patterns from single observations ("often", "always", "usually", "tends to").
- Do not add evaluative judgment where factual description suffices.
- Reference relevant sources like documentation rather than inventing explanations.

## Code comments

Write code that explains itself through naming, structure, and types; this extends the "Factual commentary" stance above.
Keep history, dates, measurements, task or ticket ids, `logs/` paths and section banners out of comments; where a repository has a comment gate, it judges the comments of each published commit for these.
Doc comments are API-contract documentation and flow into generated `docs/reference/` material, so the language skills' requirements for them (Rust `///` and `//!`, Haskell Haddock, Python and TypeScript docstrings, nix module option descriptions) remain in force; what they may say is limited as for any comment.

A comment is read by whoever next edits the lines beneath it, holding the repository and nothing else, and it qualifies only as a constraint on that edit which the code cannot show: an invariant another file depends on; an external constraint such as an API quirk, hardware limit, or protocol-mandated ordering, with its link; a workaround for an external bug, with the upstream issue or pull request; a correctness, security, concurrency, or numerical-stability footgun the next editor would plausibly reintroduce.
The test is whether an editor who never read the comment would break something.
A design file's reasoning qualifies only as the constraint it imposes: state that constraint, and leave the alternatives weighed, the evidence and the decision to the design file.
When the comment would explain surprising behaviour of our own code, change the code instead: a name, a type, an extraction.
History and evidence belong in the commit message, where `git blame` leads, and behaviour in the option's description or documentation comment; this holds for docstrings and for comments in scripts embedded in Nix strings.

| Written | Instead |
| --- | --- |
| `# The hand-off to the gateway (design D4).` above `handoffWithoutClientCert` | Nothing: the attribute name and `clause.handoff` say it, and the design's reasoning stays in its design file. |
| `# CI: median 130 s, slowest 563 s, 576 runs in 30 days` above `worker-arm64.class = "medium";` | The class alone; the durations and their window go in the commit message. |
| `# Size classes (size-class design D1, D2): the median of the CI's uncached runs of at least 1 s, read 2024-03-11 (logs/durations-20240311.log).` | How a class is chosen, once, in the `sizeClasses` option's description; the date and the log in the commit message. |
| `# Whether the host runs the gateway.` above the argument `gateway ? false,` | Rename the argument `runsGateway ? false` and write no comment. |
| A twelve-line header opening `# Behavioural check of retry-upload.patch (F12): in every build …` that retells the cases and the mutants | One line saying what the check fails on; the cases are in `test_retry_upload.py`, the mutants in `mutants`, the rest in the commit message. |
| `# … a standalone check judging every peer cost 454 MB of evaluation for its drvPath and was replaced by it.` | `# Judge in the machine checks, which already evaluate each configuration; a standalone check over every peer costs far more evaluation.` The figure and the replaced check go in the commit message. |

| What you will tell yourself | The answer |
| --- | --- |
| "This records why the design chose X." | The design file records it; the comment states only the constraint the choice leaves on the next edit. |
| "The next reader will want the benchmark." | The commit message has it, and `git blame` on the line leads there. |
| "It is only a pointer to the task." | A reader of the file cannot open it; state what it stood for, or nothing. |
| "Without the date nobody knows if it is still true." | A comment states what holds now; the commit that made it true carries the date. |
| "It is a docstring, not a comment." | Docstrings, doc comments and embedded-script comments are held to the same limits. |
| "The code is too subtle to follow without it." | Rename, retype or extract until it is not, then see what is left to say. |

Comments that fail this bar are noise: restating the code in prose, narrating control flow the structure already shows, section-divider banners, commented-out code (delete it; version control retains the history), and TODO or FIXME notes without an issue reference or owner.
Treat removing such comments as a standing responsibility rather than one gated to the file or change you are currently working on: when you encounter noise comments in the project's own code, remove them, and a comment-only cleanup is a legitimate standalone change.
This breadth is bounded by safety rails that are never relaxed.
Never alter vendored, third-party, generated, upstream-mirrored, or otherwise externally-owned trees, including any path bearing a `DO NOT EDIT` marker or designated by the repository as a mirror.
Never remove any item in the load-bearing list below.
When uncertain whether a comment is load-bearing or whether a tree is externally owned, leave it and surface the question rather than deleting; the cost of deleting one rationale-bearing comment exceeds the cost of leaving several redundant ones.

Some comments are load-bearing and must never be removed or rewritten as incidental cleanup, regardless of the bar above:

- License and SPDX headers, and copyright banners required by license terms.
- Shebang lines (`#!/usr/bin/env bash`, `#!/usr/bin/env python3`).
- Source encoding declarations (`# -*- coding: utf-8 -*-`).
- Linter and type-checker pragmas: `# type: ignore`, `# noqa`, `# pyright: ignore`, `# ruff: noqa`, `# shellcheck disable=SCxxxx`, `// eslint-disable`, `// @ts-expect-error`, GHC `{-# ... #-}` pragmas.
- Formatter directives: `# fmt: off` and `# fmt: on`, `// prettier-ignore`, nix formatter control comments, `// rustfmt::skip`.
- Public-API docstrings and doc comments that generate published documentation. Preserve these even when terse; tighten wording only as a deliberate documentation edit.
- Rust `// SAFETY:` comments on unsafe blocks, and the per-exclusion "explain why" comments other skills require (for example nix-unit package exclusions); these are the canonical truly-exceptional cases.
- Code-generation markers (`// Code generated ... DO NOT EDIT.`, `# Generated by ...`, managed-block `BEGIN` and `END` sentinels) and any comment parsed by tooling as a directive (`//go:generate`, `// go:build` and cfg conditional-compilation comments, `cython:` directives, dependency-pin annotations).

## File organization

- Never pollute the repository root or other working directory with markdown files. Always place these types of working notes in suitable paths like: `./docs/notes/[category]/[lower-kebab-case-filename.md]` where you may need to create the directory if it doesn't exist before writing the file. See "Working notes" in `preferences-documentation` for lifecycle management and integration with formal documentation.

### File length and modularization

Files should remain comprehensible as cohesive units.
As files grow, split along responsibility boundaries rather than at arbitrary line counts.

Soft guidance thresholds:
- Under 500 lines: generally appropriate
- 500-800 lines: consider extracting distinct sections
- Beyond 800 lines: likely needs splitting unless genuinely single-purpose

For code, extract modules with clear interfaces using the language's import mechanism.
For documentation, create index files linking to subpages or organize into subdirectories.

Create subdirectories when extractions form natural hierarchies or exceed 4-5 related files; otherwise sibling files with cross-references suffice.

Avoid splitting when it would fragment a genuinely cohesive unit or create excessive coupling through circular references.

### Log capture and scratch output

Log files captured with `tee` during long-running commands live in a repository's `logs/` directory, named with a lower-kebab-case identifier and a timestamp suffix, matching the command form given for long-running commands:

```bash
mkdir -p logs/<category> && <command> 2>&1 | tee logs/<category>/<lower-kebab-identifier>-$(date +%Y%m%d-%H%M%S).log
```

Every new file under `logs/` goes in `logs/<category>/`, never directly in `logs/`.
The category is the OpenSpec change id the work serves, otherwise its Linear key, otherwise the name of the session writing it; `logs/todo/` is the queues' category.
Existing files are not moved, because commits, OpenSpec changes and queues cite their paths.

Before writing there, verify that `logs/` is actually ignored by that repository.
If it is not ignored, write to `$XDG_STATE_HOME/agent-logs/<repo>/` instead and report the missing ignore entry rather than adding it silently.
Never leave an untracked, unignored file inside a jj working copy; see the `jj-version-control` skill's `hazards.md` for why a tracked log file is harmful once jj has begun snapshotting it.
Never delete logs within a session.
Pruning anything older than fourteen days is an explicit maintenance action only, never a side effect of other work, and it follows these retention rules:

- A file under `logs/` older than fourteen days is kept in place while a queue under `logs/todo/`, an OpenSpec change, a tracked file, a commit or change description, or a kept note under `logs/` cites its path; `logs/todo/` is kept whole.
- Any other file is archived to `~/archive/<repository>-logs/` as one zstd-compressed archive per topic and month, and is removed only after that archive has been listed back and the listing matches the files.
- Only an uncited raw trace or downloaded artifact may be deleted without archiving, and only after the person has explicitly approved the list of files to delete.

Scripts that sessions run do not live under `logs/`.
When writing code, follow the XDG Base Directory specification for config, cache, and data paths.
Keep a scratch directory for agent working output rather than scattering it across the working tree.

## Development workflow and tooling

### Pre-implementation checkpoint

Before transitioning from planning to implementation, materialize the plan into concrete commitments.
Determine precisely which files and directories will be modified, created, or removed.
Define the grouping and sequence of commits with draft commit messages.
Specify how each commit or collection of changes will be verified as useful progress: passing new or existing tests, producing observable output, improving conceptual clarity, or satisfying other criteria appropriate to the change.
This checkpoint converts abstract plans into auditable intentions, reducing rework from misaligned assumptions.
For each proposed change, identify the confidence level the verification plan is expected to achieve and whether the verification would be severe — would it fail under plausible incorrect implementations?
See `preferences-validation-assurance` for the severity criterion and confidence promotion chain.

- Always at least consider testing changes with the relevant framework like bash shell commands where you can validate output, `shellcheck` for shell scripts, `cargo test`, `pytest`, `vitest`, `nix eval` or `nix build`, a task runner like `just test` or `make test`, or `gh workflow run` before considering any work to be complete and correct.
- Be judicious about test execution. If a test might take a very long time, be resource-intensive, or require elevated security privileges but is important, pause to provide the proposed command and reason why it's an important test.
- Local test execution is the primary feedback loop during development.
  Run tests iteratively as you work, fixing issues before committing.
  CI workflow verification is a distinct stage that occurs when validating a branch for merge/pull request, not during routine local development.
- Choose the narrowest verification that could actually falsify the change at hand.
  An evaluation-only change — documentation, skill text, prose, a module option description, anything that alters no derivation — is verified by `nix eval` on the affected attribute, and a build adds nothing.
  A change affecting one check is verified by `nix build .#checks.<system>.<name>` for that check.
  The full parallel run over every check is for a change that reaches the whole repository, or whose reach you cannot tell; it is neither a routine iteration step nor a fixed step before every pull request, because CI runs the whole set there.
  The reason is cost against information: a full run takes minutes to hours and, for a one-file change, tells you almost nothing the targeted check does not, and spending it wantonly trains the habit of not knowing which check actually covers your change.
  This is about scope for the moment rather than building individual tests instead of the check set — the parallel runner exists so that coverage never has to be traded for speed.

### CI workflow log verification

When validating changes for merge, retrieve and analyze complete workflow logs across both CI backends (GitHub Actions and the repository's Nix CI) via the recipes in the `ci-log-verification` skill: wait with `gh run watch`, download full log archives, and use `PAGER=cat gh pr checks <N>` to route each check to its backend before analysis.

### CLI tools and repository lookup
- Use performant CLI tools matched to task intent:
  - File search (by name/path): use `fd` instead of `find`
  - Content search (within files): use `rg` (ripgrep) instead of `grep`
  - Disk usage (directory sizes): use `diskus` instead of `du -sh`
  - Clipboard (copy to system clipboard): use `cb copy` (`clipboard-jh`) instead of platform-specific `pbcopy` (macOS) or `xclip`/`xsel` (Linux); an agent in a herdr pane on a remote Linux host (`HERDR_ENV=1` with `SSH_CONNECTION` set) pipes to `osc52-pane` instead, because `cb` writes its OSC 52 sequence to stdout, which the agent's tool call captures before it reaches the pane
  - Notification (push alert to user): where `ntfy-send` is installed, use `ntfy-send "<message>"` where `<message>` includes the repo name and summarizes the completed task (default topic is the local hostname; override with `ntfy-send "<message>" <topic>`)
- When a repository is named, or a substantive technical claim is about to rest on a project's source, options, defaults, API, or upstream documentation, resolve it to a local copy before reasoning about it; see `dependency-source-acquisition` for both lookup kinds, the `(see local)` marker directive, and GitHub file, issue, and PR URL handling.
