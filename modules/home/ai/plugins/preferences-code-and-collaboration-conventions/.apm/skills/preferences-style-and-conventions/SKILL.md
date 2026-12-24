---
name: preferences-style-and-conventions
description: Style and formatting conventions for code, documentation, naming, and file organization. Load when reviewing style consistency or setting up new files.
---

# Style and Conventions

`preferences-prose-clarity` governs the prose itself; this skill has formatting, names, comments, files and checks.

## Markdown and text formatting

- One sentence per line in Markdown, text and documentation files in a repository. Text sent to a forge or tracker follows the next section instead.
- Explain in prose, and keep lists for separate items. Rarely more than three levels of headings.
- Bold only for critical emphasis within a sentence, not for labels or key terms where plain text does; italic for subtle emphasis.
- No emojis in code, comments, documentation or Markdown unless the person asks for them.
- Titles and frontmatter: `preferences-documentation` §"Markdown formatting conventions".

## Forge and tracker text

**Never hard-wrap it.** This covers titles and bodies of pull requests and issues, review and issue comments, and Linear descriptions and comments.
Each paragraph and each list item is one line, because GitHub renders every newline there as a line break.
Code blocks, tables and preformatted output keep theirs.

Commit messages keep git's convention: a subject of at most 72 characters and a body wrapped at 72 columns.
Where a tool copies commit bodies verbatim into the pull request, such as `mergify stack push`, write that commit's body with one line per paragraph; a publishing script may instead reflow them itself.

**Never cite another GitHub repository's issue, pull request or discussion** by number or link in anything that lands on GitHub: not `owner/repo#123`, not `owner/repo!123`, not `https://github.com/<owner>/<repo>/issues/<n>` (or `/pull/`, `/discussions/`) under any host prefix, `www.github.com` and `redirect.github.com` included.
GitHub turns each mention into a backlink on the other project's issue, which notifies its participants and which we cannot remove.

- Describe the upstream issue in words, by its title or what it says, or name the repository without a number. The full reference goes into the Linear issue, whose description and comments may and should cite other repositories.
- The repository's own `#123` is allowed in the bodies and comments of its pull requests and issues.
- Commit messages are stricter: no issue or pull-request reference at all (`preferences-git-version-control` §"Commit formatting").
- Files in a repository are outside this rule, because GitHub creates no backlinks from file contents.

## Terms the reader can resolve

Before you send text to a person or another agent, check each term against what that reader can look up: in the repository, in a system they can open, or in a definition in the same text or exchange.
Replace any other term by what it stands for.

Commit messages, pull requests, issues, code comments, documentation and messages shown to users are read later by someone who was not there.
Labels invented to coordinate the work stay out of them: stage, wave or task numbers, codes such as Q1 or D3, agent and session names, "the operator", "the plan", and jj change ids of unpublished work.
State what holds now and the reason, not who decided it or when.
An OpenSpec change's own files, ADRs and other decision records may keep both the labels and the record of the decision.

## Naming and case conventions

- Lowercase by default, except for code conventions such as PascalCase, acronyms and proper nouns.
- Complete sentences, titles and headings start with a capital letter and otherwise use sentence case.
- No words in capitals for emphasis ("IMPORTANT", "WARNING"), except in error handling, in logging and in quotations.
- File names are never all capitals, unless a tool or convention fixes the name, such as `README.md`. Markdown files, and files whose language has no convention of its own, are lowercase kebab-case.

## Factual commentary

In code comments, documentation and commit messages, state what the code does, without judgement.
Do not guess at causes, motives or intent when you saw only an effect, and do not make a habit ("often", "always", "tends to") out of one observation.
Refer to a source instead of inventing an explanation.

## Code comments

A comment is read by whoever next edits the lines beneath it, holding the repository and nothing else.
The test is whether an editor who never read it would break something.

**What qualifies** is a constraint on that edit which the code cannot show:

- an invariant another file depends on;
- an external constraint, such as an API quirk, a hardware limit or an order a protocol demands, with its link;
- a workaround for an external bug, with the upstream issue or pull request;
- a trap in correctness, security, concurrency or numerical stability that the next editor would plausibly bring back.

A design's reasoning qualifies only as the constraint it leaves; the alternatives and the evidence stay in the design file.
When a comment would explain surprising behaviour of our own code, change the code instead: a name, a type, an extraction.

**What never goes in:** history, dates, measurements, task or ticket ids, `logs/` paths, section banners.
History and evidence belong in the commit message, where `git blame` leads; behaviour in the option's description or the documentation comment.
A repository's comment gate, where it has one, judges the comments of each published commit for these.

Documentation comments stay required where the language skills require them (Rust `///` and `//!`, Haddock, Python and TypeScript docstrings, Nix option descriptions), and the same limits hold for what they say; so they do for comments in scripts embedded in Nix strings.

Examples, and answers to the usual excuses for a comment that does not qualify, are in [references/comment-examples.md](references/comment-examples.md); read it when you are unsure or when a gate has blocked a comment.

### Removing comments

Noise is what restates the code or narrates visible control flow, section banners, commented-out code, and a TODO or FIXME without an issue or owner.
Remove it wherever you meet it in the project's own code, not only in the files of your change; a commit that only removes comments is legitimate.
`preferences-comment-cleanup` has the workflow for a whole tree.

These limits are never relaxed:

- Never touch vendored, third-party, generated, upstream-mirrored or otherwise externally owned trees, including any path marked `DO NOT EDIT` or named by the repository as a mirror.
- When you are unsure whether a comment is needed or a tree is ours, leave it and ask. One lost reason costs more than several redundant comments.
- Never remove or rewrite these as cleanup:
  - licence and SPDX headers, and copyright notices a licence requires;
  - shebangs, and encoding declarations (`# -*- coding: utf-8 -*-`);
  - linter and type-checker pragmas: `# type: ignore`, `# noqa`, `# pyright: ignore`, `# ruff: noqa`, `# shellcheck disable=SCxxxx`, `// eslint-disable`, `// @ts-expect-error`, GHC `{-# ... #-}`;
  - formatter directives: `# fmt: off` and `# fmt: on`, `// prettier-ignore`, `// rustfmt::skip`, those of Nix formatters;
  - docstrings and documentation comments of a public API, even terse ones; their wording changes only as a deliberate documentation edit;
  - Rust `// SAFETY:`, and the reason another skill requires beside an exclusion, such as a package excluded from nix-unit;
  - generated-code markers (`// Code generated ... DO NOT EDIT.`, `# Generated by ...`, `BEGIN` and `END` of managed blocks) and every comment a tool reads as a directive: `//go:generate`, `//go:build` and other conditional-compilation comments, `cython:` directives, annotations of dependency pins.

## File organization

- Never leave working notes in the repository root or another working directory. They go to `docs/notes/<category>/<lower-kebab-case>.md`; their lifecycle is in `preferences-documentation` §"Working notes".
- Split a file along responsibilities, not at a line count. From about 500 lines look for a part to extract; beyond 800 it should be split unless it truly has one purpose. Do not split what belongs together or what would refer to itself in a circle.
- Use sibling files that refer to each other, and a subdirectory from more than four or five related ones. Documentation split this way gets an index.
- Code follows the XDG Base Directory specification for configuration, cache and data.

### Log capture and scratch output

```bash
mkdir -p logs/<category> && <command> 2>&1 | tee logs/<category>/<lower-kebab-identifier>-$(date +%Y%m%d-%H%M%S).log
```

- **Every new file goes in `logs/<category>/`**, never directly in `logs/`. The category is the OpenSpec change id the work serves, otherwise its Linear key, otherwise the name of the session writing it; `logs/todo/` is the category of queues. Existing files are not moved, because commits, changes and queues cite their paths.
- **First verify that the repository ignores `logs/`.** If it does not, write to `$XDG_STATE_HOME/agent-logs/<repo>/` and report the missing entry; do not add it silently.
- **Never leave an untracked file that is not ignored in a jj working copy**; `jj-version-control` `hazards.md` says why.
- **Never delete logs within a session.** Pruning is an explicit maintenance action, never a side effect of other work, and concerns only files older than fourteen days:
  - A file stays in place while a queue under `logs/todo/`, an OpenSpec change, a tracked file, a commit or change description, or a kept note under `logs/` cites its path. `logs/todo/` is kept whole.
  - Any other file is archived to `~/archive/<repository>-logs/`, one zstd-compressed archive per topic and month, and removed only after that archive has been listed back and the listing matches the files.
  - Only an uncited raw trace or downloaded artifact may be deleted without archiving, and only after the person has explicitly approved the list of files to delete.
- Scripts that sessions run do not live under `logs/`.
- Keep one scratch directory for working output instead of scattering it over the tree.

## Development workflow and tooling

### Pre-implementation checkpoint

Before you go from planning to implementing, write down:

- which files and directories you will change, create or remove;
- the commits, in order, with draft messages;
- how each will be verified, what confidence that gives, and whether the check would fail for a plausible wrong implementation (`preferences-validation-assurance`).

### Verification

- Do not call work complete before you have considered a test of it, with whatever fits: a command whose output you can check, `shellcheck`, `cargo test`, `pytest`, `vitest`, `nix eval`, `nix build`, a task runner like `just test` or `make test`, or `gh workflow run`. Test locally and repeatedly while you work, and fix what fails before you commit; CI is the later stage for a branch about to merge.
- An important test that is very long, resource-intensive or needs elevated privileges: stop, and give the person the command and the reason for it.
- Choose the narrowest check that could show this change to be wrong. Text, or an option description, that alters no derivation needs `nix eval` of the affected attribute. A change under one check needs `nix build .#checks.<system>.<name>`. The full run is for a change that reaches the whole repository or whose reach you cannot tell, not a routine step before each pull request, because CI runs everything there.

### CI workflow log verification

Before a merge, read the complete logs of both CI backends, GitHub Actions and the repository's Nix CI, as `ci-log-verification` describes.

### CLI tools and repository lookup

- `fd` instead of `find`, `rg` instead of `grep`, `diskus` instead of `du -sh`.
- Clipboard: `cb copy`, not `pbcopy`, `xclip` or `xsel`. In a herdr pane on a remote Linux host (`HERDR_ENV=1` and `SSH_CONNECTION` set) pipe to `osc52-pane` instead: `cb` writes its escape sequence to standard output, where the agent's tool call swallows it.
- Notifying the person: `ntfy-send "<message>"` where it is installed, with the repository's name and what was finished. The topic is the local hostname, or a second argument.
- When a repository is named, or a claim is about to rest on a project's source, options, defaults, API or documentation, find a local copy first: `dependency-source-acquisition`.
