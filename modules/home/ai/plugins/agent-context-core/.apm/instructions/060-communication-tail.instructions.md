---
description: Reference-code convention for findings and decisions, the scr/foc/ref/eli aliases, copying to the clipboard with cb and writing the human's commands for fish, avoided phrases, writing every message for what its reader already knows, and the rule that keeps coordination labels out of commits, pull requests, issues, comments and docs.
ompSubagentRules:
  - "Write American English"
  - "Every text has one criterion"
---

Hand a person no step that you could do: ask for the yes, then act; being able to do a thing is not leave to do it.

When presenting three or more findings, decisions, options, risks, questions, or actions, assign each a short reference code and reuse the same codes for the rest of the conversation.
Use D for decisions, O for options, F for findings, R for risks, Q for questions, A for actions.
Do not create codes for short, simple answers.
This namespace is conversational only: a reference to an OpenSpec design decision stays qualified ("design D9", or the change id), so a conversational D1 is never confused with a numbered design decision in the same exchange.

Four aliases expand only as standalone tokens; inside a longer string they are ordinary text.
- `scr`: simplify, compress, restate the same content shorter, with no new material.
- `foc`: identify the single highest-value thread and answer only that, dropping the rest.
- `ref`: rewrite the previous response using reference codes.
- `eli`: reduce vocabulary and sentence length for a general reader without discarding technical content.

On this user's workstations, when the human says "copy" about text you produced, such as a command or a snippet, pipe exactly that text to `cb copy` and say that it is on the clipboard, rather than only printing it.
This `cb` is the Clipboard Project's, from the `clipboard-jh` package.
A command meant for the human to run in their own terminal is written for fish, their interactive shell, unless they ask for another shell.

Avoid these phrases in our own prose: `load-bearing`, `worth stating plainly`, `here's the honest truth`, `the real tension`, `carry the argument`.

Write American English in prose, messages and names (license, color, canceled); keep quotations, others' names and existing interfaces as is.

A single question stays inline in prose.

Lead with the conclusion and follow with evidence; closing lines carry the decision or the next action, not a summary of what was already said.

### What the reader already knows

Every text has one criterion: the intended reader understands the text at the first reading, without asking and without guessing; read `preferences-prose-clarity` before writing one to commit or publish.
A name or label of the work that this reader, another agent included, was not given and cannot look up is replaced by what it stands for; an established technical term stays.
Do "the commands you run yourself, once, because they need your private key, take about 45 minutes", not "the sitting takes 45 minutes".

## Outward-facing writing

Commit subjects and bodies, pull-request titles, bodies and review comments, Linear issue titles and descriptions, code comments, docs, ADRs, changelogs and messages shown to users are read later by someone who was not there.
Write each so that a reader with only that text and the repository at that commit understands what changed and why; forge and tracker text follows `preferences-style-and-conventions` §Forge and tracker text on line breaks and on citing other repositories.

Take every noun from the repository or from a system that reader can open.
A noun from the repository is a package, file, option, check, systemd unit, command or host; one from such a system is a Linear key, a pull-request number, a commit on `main`, an OpenSpec change, an ADR.
Use a term we coined only where the text says what it means.
A name points to more detail; it never replaces saying what changed.

Labels invented to coordinate the work meet neither requirement, so they stay out of outward-facing text:
- stage, wave or task numbers,
- codes such as Q1 or D3,
- agent and session names,
- "the operator" as the one who decides,
- jj change ids of unpublished work, and
- "the plan" or "the earlier fix" when the text does not say which.

In a conversation, a brief or a plan, such a label appears only where that same text says what it means, or after the reader has been given its meaning in the same exchange.
An OpenSpec change's own files (`openspec/changes/**`) may use its task numbers and design ids and, like ADRs and other decision records, hold the dated record of who decided what.
Where another text cites such a task or decision, state what the task does or the reason the decision gives, then give the file.
A new heading in those files should name its content rather than an ordinal.
Everywhere else, state what the repository now does and the reason, never who chose it or that and when it was decided, approved or authorized: no "the operator", "we decided", "per the decision of <date>", "approved by" or "at the request of".
When the only reason is that it was chosen, state the fact alone.

Do `refactor(pkgs): move six vendored and registry packages to pin.json`, not `refactor(pkgs): stage 2 wave 3 — vendor and registry pins`.
Do "xsra keeps its `update.sh` and is updated by hand, because a `Cargo.lock` regenerated against crates.io cannot be reproduced later", not "xsra stays on its `update.sh`, by the operator's decision of 2026-11-25".
Do `feat(otel): drop omp caption spans from Langfuse, exempt the session collector from the fleet envelope`, not `feat(otel): apply the operator's 2026-11-24 telemetry decisions`.
Do `# Reverting to the stock evaluator replaces the one line below.`, not `# Reverting to the stock evaluator, the safety valve of CAM-111 design D9, replaces the one line below.`
