---
name: preferences-documentation
description: Documentation conventions including structure, formatting, and maintenance practices, including how the AMDiRE-shaped docs/development/ tree relates to an openspec/ corpus and where a satisfaction argument belongs. Load when writing or reviewing documentation, or when deciding whether content belongs in docs/ or in the openspec/ corpus.
---

# Documentation

There are three tiers, and none of them is written for agents only:

- **User documentation** in `docs/`, by the four kinds of [Diátaxis](https://diataxis.fr): learning, accomplishing a task, understanding, looking up.
- **Development documentation** in `docs/development/`, in the shape of [AMDiRE](https://arxiv.org/abs/1611.10024): context (why), requirements (what), architecture (how), and the links between them.
- **`README.md` files** in the source tree: what someone must know to work in that directory.

Agents read whichever tier serves the task, so everything an agent needs is something a human can read.
`preferences-prose-clarity` governs the prose in all three.

## The order of a project's documentation

Taken together, a project's texts answer four questions in this order, from the READMEs and other Markdown files in the repository to its documentation site:

1. **Which problem does this exist for?**
2. **What is there?** Each part is named by the piece of the problem it serves.
3. **How does it work?** It is taught on one example that is carried through the pages that teach.
4. **What has the reader now?** The first problem again, solved on that example, with what the solution costs and what it does not do.

- **Each kind of text has its share.** The root `README.md` gives the problem, a map of the parts and the first step. Without a documentation site it answers all four, briefly. The tutorials and the explanations teach on the example. A guide starts from a task of the reader's own. A reference page is for looking up, and links to the reason for what it lists.
- **Test each part by the motive it serves.** A part that serves none lacks its reason in the text, or does not belong in it.
- **Take each motive from the requirements and the decision records.** Where they say what the project does and not why, the reason is missing: ask the person who decided, and never write one afterwards to fit. If nobody can tell, say that the reason is not recorded.

## How a README, a chapter or a specification is made

This order is for a text that is new or written anew, and its length follows from what its reader must be able to do.
When the source changes, whoever changes it changes the sentences that it made wrong, and no others.

1. A fresh session writes it from the source (the code, or for a specification the requirements and decisions it rests on), not from the present text. A fresh session has seen neither the work that built the thing nor the present text; a subagent given only the brief and the source qualifies. The session that built the thing takes its own names and assumptions for known, and it repeats the wording it has read and written for hours, the present text included.
2. The brief names the reader: what they know, what they do not know, and what they must be able to say or do afterwards.
3. A pattern or a term is named only where the source implements it, and the text says where the source departs from it.
4. Those who know the source check the facts and send corrections. They rewrite no sentence.
5. A test reader reads the text alone (`preferences-prose-clarity`, "The check"), and the writer mends what it reports.
6. Nobody polishes the text afterwards: a pass for style changes sentences whose facts and reader have been checked, and nobody checks them again.

## Location

- Most repositories keep active documentation in `docs/`; some also have a `site/`, `website/` or `nbs/`.
- The `README.md` in the repository root is short and links to the documentation site, unless there is none yet.

## The README hierarchy

A README in a branch of the tree states its directory's contract and lists its children, so that a reader can navigate downward.
A README in a leaf states only the contract.

READMEs are ordered by place, and `docs/` by what its reader wants.
A README answers, for someone about to change something in its directory, what this place is, what must not break and where to go next.
A page of `docs/` is for someone who uses, studies or contributes to the project.

- **Where the two touch**, the README has one sentence and a link, and `docs/` has the full text.
- **What holds for the whole repository and needs more than a few sentences**, such as how a change lands, stands under `docs/about/`, and the root `README.md` links to it.

- **A README earns its place** if someone editing files in the directory would get something wrong without it. A directory whose contents describe themselves needs none, such as a tree of skills with their own frontmatter. Expect tens in a repository, not hundreds. Delete one that paraphrases its own directory listing.
- **No instruction file for agents in a directory**, such as an `AGENTS.md` that only points to the `README.md` beside it: no human would ever open it. State a convention once, in a skill.
- **Its readers** are people and agents who open the tree, on a forge or at a keyboard. A documentation site normally does not render it.
- **What is true of a whole directory goes here**, not into a comment in each file: "this tree is generated, and regenerating it discards local edits" is one sentence here.
- **Three kinds of comment cannot move here**, because their position is what makes them work: license headers, shebangs, encoding declarations and linter or formatter pragmas; docstrings and documentation comments; notes on correctness and safety beside the block they guard.
- **Move only what changes rarely.** A stale comment is in view when the code beside it changes; a stale README two directories up is not. Volatile facts stay next to the code.
- **Update it when the directory's contract changes**, or when a child it lists is added or removed, not whenever a file inside changes.

## Diagrams

Draw a diagram where the shape cannot be seen in the tree or in the text: dependency direction, layers, a lifecycle, a state machine, a data flow.
Do not draw an inventory, nor what a short list states exactly: a picture of a directory's children is a second copy of the file system, and only the copy can drift.
`preferences-architecture-diagramming` chooses the format; an architecture diagram is a view of one model, and Mermaid in Markdown suits a small flow.

In a README such a drawing stands right after the sentence that says what the place is for, and before the prose that explains the parts.

- **One drawing answers one question**: which part uses which, how a request flows, which states there are. A second question gets a second drawing.
- **Keep it as text in the repository**, as Mermaid in the Markdown or as an SVG file beside the README. Both show on the forge, and both change in the commit that changes what they show.
- **Mermaid for boxes and arrows** that a layout engine can place: a flow, a sequence, states, dependencies. The forge draws it in the reader's theme.
- **SVG where position carries meaning**, or where Mermaid cannot draw it: steps side by side, a screen, a timeline. Include the file as an image. It takes no colors from the page, so give it a background of its own. If it also has colors for a dark scheme, look at it on a light and on a dark page, since the scheme it is given need not be the theme the reader chose on the forge.
- **Say in words what the drawing shows**, in a sentence beside it and, for an SVG, in its `alt` text. The words serve whoever does not see the drawing, and a search.

## Structure

```
docs/
├── tutorials/  guides/  concepts/  reference/    # Diátaxis; reference/ is optional
├── about/               # contributing, conduct, links into development/
├── development/
│   ├── index.md
│   ├── context/         # index.md, context.md: problem domain, stakeholders, objectives
│   ├── requirements/    # index.md with the traceability matrix, requirements.md
│   ├── architecture/    # index.md, architecture.md, adrs/
│   └── traceability/    # index.md, testing.md, satisfaction.md
└── notes/<category>/    # working notes, never rendered
```

- Many projects begin with `docs/development/` only and add the user documentation later.
- Each document starts as one file. When it grows, split it by its major subsections into files with descriptive names (`context.md` into `stakeholders.md`, `objectives.md`, `constraints.md`), and make `index.md` the table of contents. When that is not enough, add directory levels.
- Keep requirements, architecture decisions and the changes that implement them linked in both directions.
- The world/machine boundary does not coincide with these directories: a requirement about the world alone has no place in `requirements/`, and `architecture.md` mixes specification with what lies below it. Before you decide which directory a passage belongs in, read `preferences-requirements-engineering` §"The shear against AMDiRE", which also says how to repair it with a designation table; `ubiquitous-language` has the record for each term.

### Architecture decision records

They live in `docs/development/architecture/adrs/`.
Read [references/adr-conventions.md](references/adr-conventions.md) before you write, review or supersede one.

### Working notes

`docs/notes/<category>/` holds drafts that are not yet documentation, in lowercase kebab-case files.

- **They never appear in a rendered site.** Exclude the directory in the documentation system's configuration, and look at the built site to confirm it.
- **Each ends in one of two ways.** What is worth keeping is rewritten as documentation in its proper place, and the note is deleted. A note that served a finished investigation or an abandoned approach, or that other documentation has replaced, is deleted once nothing relies on what only it says.
- **Look through them regularly.** In a stable project the directory is empty or nearly so.
- **`docs/notes/README.md` is the index**: for each file or subdirectory one line on its purpose and the date it was created or last validated. Update it whenever you create, delete or substantially revise a note.

### Markdown formatting conventions

- The documentation system decides where the title stands, so look at the existing files. GitHub, mdBook and plain renderers take a first-level heading; mdBook does not process YAML frontmatter and shows it as content. Astro Starlight and some others take `title:` in the frontmatter; there the page has no first-level heading, and its sections start at `##`.
- Quote a frontmatter title that contains a colon or another special character: `title: "Title: subtitle"`.
- Consecutive lines of the form `**Term**: description` run together into one paragraph when rendered. Write two or more of them as a list, `- **Term**: description`.

## Relationship to the OpenSpec corpus

This section applies only to repositories that use OpenSpec.

A repository never contains two committed copies of the same information.
Everything normative, transactional or derived from a delta lives under `openspec/`: requirements in `openspec/specs/` (changed only through a change's deltas), the record of the work with its issues, pull requests and decisions in `openspec/changes/`, and in `openspec/changes/archive/` once it is complete.
The tree above is a view of that corpus, not a second place for it.
Most of what the tree would otherwise repeat is rendered at build time and never committed.

One projection is committed, because it says something the corpus does not: the satisfaction argument, `docs/development/traceability/satisfaction.md`.
Regenerate it as a whole when a change is archived, and never patch it: a patched table collects exactly the staleness it exists to prevent.
It lives in the documentation tree because nothing in OpenSpec would write or validate it: outside a change's own directory OpenSpec writes only `openspec/specs/`, and only from deltas.

What people write by hand in the tree is narrative context, architecture narrative with its decision records, and working notes.
None of it is normative, and none of it is another record of what the corpus states.

## Temporal provenance

### Provenance frontmatter fields

Optional, and recommended for every document in `docs/` that outlives a session.

- `created: YYYY-MM-DD`: when it was first written.
- `last-validated: YYYY-MM-DD`: when its content was last checked and found right. Update it after a check that changed nothing, and not after a mere correction of spelling or formatting. Judge staleness by this field, not by the last edit.
- `superseded-by: <path or description>`: another document replaces this one. Delete or archive the old one once nothing relies on what only it says.

### Conflict detection and resolution

No kind of document outranks another: a recently edited working note can supersede an older formal specification, and the reverse.
When you find, during any task, that two documents contradict each other, the recency of the conflicting passages is the primary signal.

- Take it from git, never from the file system's modification time, which changes on a checkout or a rebase: `git log --follow -1 --format='%ai' -- <file>` for a file, `git blame -L <start>,<end> <file>` for lines.
- Show the person the contradiction with paths, dates and lines, and let them decide which source holds. Do not silently prefer one.

## Citing source files

Name the symbol, not the line: `run_git_gc` in `lib/src/git_backend.rs`, not `lib/src/git_backend.rs:921-940`.
A line number goes wrong with every commit above it, and silently: it then points at plausible code that does something else.
A search for a symbol that has moved or been renamed finds it, or finds nothing, which is noticed.

- Where no symbol encloses the passage, name the nearest one and say what in it you mean. Leave out a citation that carries no weight.
- A claim about how something behaves at run time names the version it was checked against.
  Before such a text is published or offered to somebody, read the changelog from that version to the newest release, and correct the claim or say what was not checked.
  Only a text that describes its own repository may skip this, for a version pinned or locked there, which it names; advice for use elsewhere, such as a skill or a public guide, is always compared.
- A local clone is rarely at the revision that is installed. Use it to confirm that a symbol exists, not to look up its line.
- **A generated copy is not the source.** Files that a build puts in a second place, such as documents linked by home-manager, change only when the build runs again. Check an edit against the source tree, and never edit the copy.
- Two things hide that such a copy is stale: a Nix store path always reports a modification time in 1970, and `rg` without `-L` does not descend into a symlinked directory and reports nothing, which looks like "no match".

## Code

Prefer the language's documentation comments to inline comments, because reference documentation is generated from them.
Whether an inline comment should exist at all, and when to remove one, is decided in `preferences-style-and-conventions` §"Code comments".

## Maintenance

Update documentation in the same session as the code, in commits of its own beside the related code commits (`preferences-git-version-control`).

| What changed | What to update |
|---|---|
| problem domain, stakeholders | `docs/development/context/` |
| requirements | `docs/development/requirements/`; with OpenSpec, a change's delta specs instead |
| design, components, technology | `docs/development/architecture/` |
| test strategy, validation | `docs/development/traceability/` |
| behavior | user documentation and the root `README.md` |
| status of the work | nothing in `docs/` |

Remove, merge and rework documentation wherever it no longer matches the code.
