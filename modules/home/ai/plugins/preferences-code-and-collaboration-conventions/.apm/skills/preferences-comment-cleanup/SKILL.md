---
name: preferences-comment-cleanup
description: Uncomment-driven workflow for auditing and removing noise comments while preserving protected markers, as the operational arm of the code-comments policy. Load when you remove comments, strip comments, uncomment or declutter code, run a comment cleanup, or systematically prune noise comments across a subtree.
---

# Comment cleanup

## Scope

This skill is the operational enforcement arm of the code-comments policy defined in `preferences-style-and-conventions` §"Code comments"; it does not restate that policy but drives it over real trees.
It is a workflow sibling to `preferences-git-history-cleanup`, and like it, a comment-only cleanup is a legitimate standalone change.
The tool's own usage skill is `uncomment`, written by its upstream; load it for the commands, the scan record fields, `keep`, tag linting, configuration layering and the Rust library.
This skill adds what that one leaves out: the policy's cautions about what uncomment removes by default and why it never runs unattended, the classification gate between census and apply, and a hardened configuration, the `uncomment.toml` template beside this file.

## Needs

- `preferences-style-and-conventions`: its §"Code comments" is the policy and the list of comments to keep that the classification applies.
- `uncomment`: it documents the commands, scan record fields, `keep` and configuration layering that the workflow uses.

## The tool: uncomment

The workflow is built on [uncomment](https://github.com/polylint/uncomment), a tree-sitter comment remover.
It comes from the Nix configuration or dev shell where the environment has one, otherwise from `cargo install uncomment` or another of the packages its README lists.
Its bare invocation removes every comment that it has no reason to keep.
It preserves TODO, FIXME, HACK, XXX, NOSONAR (in any case), NOTE and WARNING (upper case only), the `~keep` marker, doc comments, and linting directives (eslint-disable, clippy::, noqa, and similar) unless told otherwise, and removes everything else.
The linting directives are case-sensitive, so `# NOQA` is removed.

`--remove-todo`, `--remove-fixme`, and `--remove-doc` opt back into removing those specific preserved categories one at a time.
`--no-default-ignores` drops the pattern-based preservation (directives, license words, HACK/XXX/NOSONAR/NOTE, header markers) but still keeps TODO, FIXME, and doc comments.
Only `--no-default-ignores -r -f -d` removes these as well, and even then a `~keep` comment survives.
uncomment offers:

- `--dry-run` and `--dry-run --diff` (no writes; `--diff` without `--dry-run` writes).
- `--check`, a dry run that prints each removable comment as `path:line:col: text`.
  It exits 1 if any would be removed, 0 if none, and 2 when the check cannot complete: a missing explicit path, even next to valid ones, a rejected config, or `--diff` passed alongside.
- a `scan` subcommand that reports every comment with its verdict and preservation reason without writing anything.
- a `~keep` always-preserve escape hatch.
- path exclusion via `--exclude <GLOB>` or the `exclude` config key.
- case-sensitive substring `preserve_patterns` in a `.uncomment.toml` (global merges into per-language; `-i` on the command line is case-sensitive too).

A glob argument that matches nothing makes `--check` inspect zero files and exit 0, so read the "N file(s) checked" count rather than trusting the exit code alone.
A `~keep` on any line of a contiguous run of line comments keeps the whole run (scan reports the neighbours as `extended_by_neighbour_marker`), so one marker can shield prose you meant to cut.
Unknown config keys are a load error that aborts the run (exit 1, or 2 under `--check`).
The legacy `.uncommentrc.toml` and bare `uncomment.toml` names are still read but print a deprecation warning, which is why a walk over this skill's own directory picks up the template beside it as config.

uncomment's "warning: removed N potentially important comment(s)" message is not a dependable signal.
A small `--no-default-ignores` run that strips SPDX and `noqa` lines prints no warning at all, while a large, heterogeneous tree can trigger it under plain default flags.
`-q/--quiet` suppresses it entirely.
So the absence of this warning is not evidence that the diff needs no review.

The behavior this section and the rest of this skill describe was established against uncomment 3.12.1.

## Why uncomment is never run unattended

uncomment cannot be a repo-wide mutation engine, for the reasons in the rest of this section.
Linting and formatter directives (`fmt: off`/`fmt: on`, `prettier-ignore`, `eslint-disable`, `noqa`, `type: ignore`, `shellcheck disable`, and the rest of that family) are preserved by default anywhere in a file, not only near the top.
This was confirmed by placing such a directive past line 10.
SPDX/license/copyright word forms (`SPDX-License-Identifier`, `Copyright`, `License`, `@license`, `@copyright`) are preserved by default anywhere in a file.
But code-generation "DO NOT EDIT"/"DO NOT MODIFY"/"Code generated"/"Generated by"/"auto-generated" markers are protected only within the first 10 lines (matched there in any case).
This was confirmed by moving an identical marker from line 10 to line 11 and watching it start getting removed.
So those markers are unprotected outside that header window, and `@generated` or a bare "generated" is unprotected even inside it.

uncomment misses `# SAFETY:`, `# -*- coding: utf-8 -*-`, `WORKAROUND`, and bare `(c)` notices by default (no built-in pattern recognizes them).
It intrinsically deletes hand-written "why" prose that carries none of its recognized keywords, which is the exact rationale category the policy protects and the real reason a human-plus-agent classification gate stays between census and apply.
Its language list is not an allowlist (shell, yaml, python, javascript, and rust were all processed in the same run during verification).
While it respects `.gitignore` by default, a committed-but-generated or vendored tree that is not gitignored is walked and modified like any other source unless it is excluded with `--exclude` or the `exclude` config key.

## The workflow

Operate on one subdirectory tree at a time rather than the whole repository, e.g. `uncomment modules/apps --dry-run --diff`.

### 1. Census

If the target tree has no `.uncomment.toml` and touches languages the hardened `uncomment.toml` template doesn't cover, run `uncomment init --comprehensive` first to generate a project-scoped baseline, then layer the template's residual-gap patterns (`SAFETY:`, the coding declaration) on top.
Take a complete candidate-removal inventory without touching files.
`uncomment scan` is the census primitive: `--only removable` limits the report to what a real run would strip, and `--group-identical` collapses repeated comments into one record with a site list so a large tree stays decidable.
Every record carries a stable id that `uncomment keep --from <report>` can later turn into `~keep` markers.
Ids resolve only inside a git work tree: run outside one, `keep --id` and `keep --from` report every id as unresolved and exit 1, while `keep --match <substring>` still works.
The "important" warning is not a reliable census seed either way, so treat every removable record as a classification candidate regardless of whether a warning showed up.
On a large subtree, add `-j 0` to auto-detect the thread count instead of the default single-threaded scan.

```bash
uncomment scan modules/apps --only removable --group-identical --format text -j 0
uncomment modules/apps --dry-run --diff -j 0
```

### 2. Classify

Fan out the candidate removals across parallel agents, sorting each into `mandatory-keep`, `essential-keep`, or `slop-cut`, seeded by the `preferences-style-and-conventions` §"Code comments" list of protected comments.
When a recurring pattern needs to be spared for this run without editing the shared config, re-run census with `-i "<pattern>"` to confirm the narrower diff before committing to that classification.
When a comment must survive permanently rather than for one run, write the decision back with `uncomment keep --id <id>` (or `--from` a filtered scan report) instead of hand-editing `~keep` markers, and remember that `~keep` extends over the whole contiguous comment run.
Adversarially verify every proposed cut before applying, treating a wrong deletion of a rationale comment as high-severity.

### 3. Apply

Delete only confirmed slop, in place; essential and mandatory comments never move, so there is no lossy strip-then-restore round trip.
Run the real removal with `-q/--quiet` once the diff has already been reviewed in census, since apply no longer needs the per-file output or inline diff that step produced.
Afterwards, `uncomment <tree> --check` exits 0 only when nothing removable remains, which confirms every surviving comment is either built-in-protected, pattern-protected, or `~keep`-marked.

### 4. Commit

Group the applied cuts by subsystem into a small number of atomic commits; never commit one comment per commit.

## Safety gates

Exclude vendored, generated, and upstream-mirrored trees that are not already gitignored, with `--exclude <GLOB>` per run or the `exclude` config key, since uncomment's language list is not an allowlist.
Watch for cross-branch file collisions with any active VCS chains, and keep dry-run-first discipline before every apply.

A hardened starting config ships beside this skill at `uncomment.toml`.
3.12.1 already preserves formatter and linting pragmas, XXX, `tflint-ignore`, and license/copyright word forms by default anywhere in a file, and preserves "DO NOT EDIT"/"Generated by" markers by default within the first 10 lines.
So the config only needs to close what's still missing at any position: `SAFETY:`, the `-*- coding: -*-` declaration, `WORKAROUND`, bare copyright symbols, code-generation markers outside the header window or without the recognized phrasing, bare `rustfmt`, and managed-block sentinels.
Its patterns are case-sensitive, so the generation-marker entries list each spelling, while `WORKAROUND`, `BEGIN `/`END `, and `SAFETY` deliberately match upper case only: a lowercase "end of loop" is prose, and judging it is the classify step's job.
Copy it to the target repository root as `.uncomment.toml` and treat it as a targeted-assist config for a specific run, not a standing repo-wide policy.
A pre-existing `.uncommentrc.toml` or `uncomment.toml` there still loads but should be renamed, and any key 3.12.1 does not recognize will abort the run.
`uncomment init` in 3.12.1 starts the file it writes with a `#:schema` directive pointing at upstream's JSON Schema for editor completion; the template omits it and validates against that schema as is.

## Cross-links

The owning policy this skill enforces is `preferences-style-and-conventions` §"Code comments".
For the sibling cleanup workflow see `preferences-git-history-cleanup`; for severity grading and adversarial verification of proposed cuts see `preferences-validation-assurance`; for the classification fan-out see `dispatching-parallel-agents`; and the tool itself is upstream's [uncomment](https://github.com/polylint/uncomment).
