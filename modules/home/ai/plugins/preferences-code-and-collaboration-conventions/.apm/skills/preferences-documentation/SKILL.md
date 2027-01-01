---
name: preferences-documentation
description: Documentation conventions, covering a project's book and the presentation that opens it, the order of its contents, README files, decision records, working notes, how a text is checked against its source, when a project needs the AMDiRE-shaped docs/development/ tree, how docs/ relates to an openspec/ corpus, and where a satisfaction argument belongs. Load when writing, reordering, cutting or reviewing documentation, or when deciding whether content belongs in docs/, in a README or in the openspec/ corpus.
---

# Documentation

There are three kinds of documentation, and none of them is written for agents only:

- **The book** in `docs/`: for whoever uses, runs, studies or develops the project.
- **`README.md` files** in the source tree: what someone must know to work in that directory.
- **Requirements documentation** in `docs/development/`, in the shape of [AMDiRE](https://arxiv.org/abs/1611.10024), only where somebody needs it: context (why), requirements (what), architecture (how), and the links between them.

Agents read whichever serves the task, so everything an agent needs is something a human can read.
`preferences-prose-clarity` governs the prose in all three.

## The order of a project's documentation

Taken together, a project's texts answer four questions in this order, from the READMEs and other Markdown files in the repository to its book:

1. **Which problem does this exist for?**
2. **What is there?** Each part is named by the piece of the problem it serves.
3. **How does it work?** It is taught on one example that is carried through the pages that teach.
4. **What has the reader now?** The first problem again, solved on that example, with what the solution costs and what it does not do. In a book the limits stand early, on a page Known limitations or linked from the front page, where somebody looks who is deciding whether to use the project.

- **Each kind of text has its share.** The root `README.md` gives the problem, a map of the parts and the first step. Without a book it answers all four, briefly. The pages that teach use the example. A guide starts from a task of the reader's own. A reference page is for looking up, and links to the reason for what it lists.
- **Test each part by the motive it serves.** A part that serves none lacks its reason in the text, or does not belong in it.
- **Take each motive from the requirements and the decision records.** Where they say what the project does and not why, the reason is missing: ask the person who decided, and never write one afterwards to fit. If nobody can tell, say that the reason is not recorded.

## How a README, a chapter or a specification is made

This order is for a text that is new or written anew, and its length follows from what its reader must be able to do.
When the source changes, whoever changes it changes the sentences that it made wrong, and no others.

1. A fresh session writes it from the source (the code, or for a specification the requirements and decisions it rests on), not from the present text. A fresh session has seen neither the work that built the thing nor the present text; a subagent given only the brief and the source qualifies. The session that built the thing takes its own names and assumptions for known, and it repeats the wording it has read and written for hours, the present text included.
2. The brief names the reader: what they know, what they do not know, and what they must be able to say or do afterwards.
3. A pattern or a term is named only where the source implements it, and the text says where the source departs from it.
4. Every statement is checked against the source: for a new page or one written anew, all of them, with a record beside the draft of the statement, its source, and whether it was read there, tried, or could not be checked here; for an edit, those that it changes. Each is also compared with the rest of the page and with the other pages on the same subject. A command that could do harm is not tried on a machine in use; the record says so. Those who know the source send corrections and rewrite no sentence.
5. A test reader reads the text alone (`preferences-prose-clarity`, "The check"). For a front page, a root README or a presentation, the first question comes before facts and style: what is the project for, and what belongs together in it, in one sentence? A text can be true, clear and well ordered and still tell of one property instead of the purpose. The writer mends what the reader reports.
6. Nobody polishes the text afterwards: a pass for style changes sentences whose facts and reader have been checked, and nobody checks them again.

## The book

A small project needs only its `README.md`.
One that needs more gets a book in `docs/`, made with mdBook, with `docs/SUMMARY.md` as its table of contents.
A project of ours on another system keeps it until it moves, and follows this section except for the presentation.
In a repository that others own, their system and their order hold.

### A procedure

- Before the first command it says who can do it, what must exist already, and what it changes, above all what it deletes or cannot undo.
- Afterwards it says how one sees that it worked, and how to go back.
- In instructions that others follow for their own machine, account or data, a command has a placeholder, never the name of a real one. A page about one named machine uses that name, above all for an emergency. In a public book it leaves out addresses, accounts and serial numbers that are not public anyway.
- Somebody who does not know the project follows it literally in a clean environment before others depend on it. Until then it says that it is untried.

### Contents

- **The parts are subjects, in the words of the field**: what a reader does with the project, or a piece of it. Dividing a book into Tutorials, Guides, Concepts and Reference scatters one subject over four places.
- **Each page serves one need**: to learn, to accomplish a task, to understand or to look something up ([Diátaxis](https://diataxis.fr)). Its title or first sentence shows which.
- **Each procedure stands on one page**, and every other place links to it. Two copies of the same steps soon contradict each other.
- **The order follows from what a reader needs first.** Usually that is the front page, Getting started and Known limitations; the subjects follow, each after the ones it needs, and at the end running, developing and a glossary. What is urgent stands before what is frequent.
- **Test the order with a script.** Somebody who talks through the parts can begin each with what it needs from the one before, or with the question that one left open. Where nothing but "next" comes to mind, a part is in the wrong place or does not belong.
- **A page is there for a reader who needs it now.** Finished goals, migration plans, records of work, lists of links and general explanations of a technology are no pages. They stay in the issue tracker, the OpenSpec corpus or git history.
- **The front page says in its first sentence what the project is for.** From there each reader finds his way: who uses the project, who runs it, who develops it, and who copies it for himself. A public page does not mix what holds for everybody with what holds only for its owner's machines.
- **All commands stand on one page, and all settings on one**, where the project has them, for whoever looks one up.
- **A page that has grown is split** by its major subsections, and the page above it lists them.

### The presentation

The books of our projects open with one; elsewhere it is a choice.

- **It is told, not listed.** It begins with the problem in one case, shows the whole, leads the case through the parts, and comes back to the problem at the end.
- **What the project does not do comes after what it does**, and the last slide says what the listener can try at once.
- **The slides between have the names, the order and the nesting of the contents**, so that whoever has seen one finds his way in the other. They stop at some depth, and the pages go on. The first slide and the return to the problem have an entry too: a heading on the front page, or the page that shows the result. Only the two slides at the end may stand elsewhere than their pages, Known limitations and Getting started.
- **A slide always leads to a page or a heading; a page may stand without a slide.** Pages with steps, pages for looking up, and those for developers have none, unless the talk is for their readers. Nobody writes a page or a slide to fill a place.
- Whoever changes one changes the other in the same commit, and the build fails when they differ.
- The list of tasks follows directly below the presentation as text, for whoever comes back.

### What a book must not do

- **Depend on what it repairs.** Instructions for an emergency open when the system they are about is down.
- **Lose its readers.** Before a public page moves or goes, look for what names it: alerts, checks, skills, other repositories. Its old address leads to the page that replaces it or, where none does, to the nearest part that still exists.
- **Show what is private.** The book of a public project names nothing from a private one.

The `README.md` in the repository root is short and links to the book, unless there is none yet.

## The README hierarchy

A README in a branch of the tree states its directory's contract and lists its children, so that a reader can navigate downward.
A README in a leaf states only the contract.

READMEs are ordered by place, and `docs/` by what its reader wants.
A README answers, for someone about to change something in its directory, what this place is, what must not break and where to go next.
A page of `docs/` is for someone who uses, studies or contributes to the project.

- **Where the two touch**, the README has one sentence and a link, and `docs/` has the full text.
- **What holds for the whole repository and needs more than a few sentences**, such as how a change is submitted, is a page of the book, and the root `README.md` links to it.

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

## Requirements documentation

`docs/development/` in the shape of AMDiRE exists where somebody needs it who does not read the code or the specifications, such as a customer or an auditor, and there from the beginning.
Nobody begins it only because the shape exists.
Without it, requirements stand where the project keeps them, in `openspec/`, a formal specification or the issue tracker, and the architecture is a part of the book.
A folder `development/` with pages of the book for those who work on the project has only the name in common with this shape.

```
docs/development/
├── context/         # problem domain, stakeholders, objectives
├── requirements/    # with the traceability matrix in index.md
├── architecture/    # architecture.md, adrs/
└── traceability/    # testing.md, satisfaction.md
```

- Keep requirements, architecture decisions and the changes that implement them linked in both directions.
- The world/machine boundary does not coincide with these directories: a requirement about the world alone has no place in `requirements/`, and `architecture.md` mixes specification with what lies below it. Before you decide which directory a passage belongs in, read `preferences-requirements-engineering` §"The shear against AMDiRE", which also says how to repair it with a designation table; `ubiquitous-language` has the record for each term.

## Architecture decision records

They stand in one directory: `docs/decisions/`, or `docs/development/architecture/adrs/` in a project with requirements documentation.
A record stays as long as it explains something that somebody could otherwise undo by mistake, or something cites it. After that it goes to git history.
Read [references/adr-conventions.md](references/adr-conventions.md) before you write, review or supersede one.

## Working notes

`docs/notes/<category>/` holds drafts that are not yet documentation, in lowercase kebab-case files.

- **They never appear in a rendered site.** Exclude the directory in the documentation system's configuration, and look at the built site to confirm it. mdBook leaves out a Markdown file that `SUMMARY.md` does not list, but copies the images and data beside it.
- **Each ends in one of two ways.** What is worth keeping is rewritten as documentation in its proper place, and the note is deleted. A note that served a finished investigation or an abandoned approach, or that other documentation has replaced, is deleted once nothing relies on what only it says.
- **Look through them regularly.** In a stable project the directory is empty or nearly so.
- **`docs/notes/README.md` is the index**: for each file or subdirectory one line on its purpose and the date it was created or last validated. Update it whenever you create, delete or substantially revise a note.

## Markdown formatting conventions

- A page begins with a first-level heading, as GitHub, mdBook and plain renderers expect. Some other systems take a `title:` in YAML frontmatter instead; there the page has no first-level heading and its sections start at `##`, so look at the existing files.
- Quote a frontmatter title that contains a colon or another special character: `title: "Title: subtitle"`.
- Consecutive lines of the form `**Term**: description` run together into one paragraph when rendered. Write two or more of them as a list, `- **Term**: description`.

## Relationship to the OpenSpec corpus

This section applies only to repositories that use OpenSpec.

A repository never contains two committed copies of the same information.
Everything normative, transactional or derived from a delta lives under `openspec/`: requirements in `openspec/specs/` (changed only through a change's deltas), the record of the work with its issues, pull requests and decisions in `openspec/changes/`, and in `openspec/changes/archive/` once it is complete.
The documentation is a view of that corpus, not a second place for it.
Most of what it would otherwise repeat is rendered at build time and never committed.

One projection is committed, because it says something the corpus does not: the satisfaction argument, `satisfaction.md`.
It stands where the project's OpenSpec schema writes it, by default under `docs/development/traceability/`; whoever moves it changes the schema in the same commit.
Regenerate it as a whole when a change is archived, and never patch it: a patched table collects exactly the staleness it exists to prevent.
It lives in the documentation tree because nothing in OpenSpec would write or validate it: outside a change's own directory OpenSpec writes only `openspec/specs/`, and only from deltas.

What people write by hand in the tree is narrative context, architecture narrative with its decision records, and working notes.
None of it is normative, and none of it is another record of what the corpus states.

## Temporal provenance

### Provenance frontmatter fields

For files that no mdBook page shows, such as working notes and plans, and recommended there for every document that is kept after the session.
An mdBook page has none, because mdBook prints it as text. After a check that found no fault, a commit message says what was checked. A statement that holds only for a time carries its date in the sentence.

- `created: YYYY-MM-DD`: when it was first written.
- `last-validated: YYYY-MM-DD`: when its content was last checked and found right. Update it also after a check that found no fault, and not after a mere correction of spelling or formatting. Where a file has this field, judge staleness by it, not by the last edit.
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
| behavior | the book's page, its slide if it has one, and the root `README.md` |
| design, components, technology | the book's part on architecture, and a decision record where one is due |
| requirements | with OpenSpec, a change's delta specs; otherwise `docs/development/requirements/`, where that exists |
| problem domain, test strategy | `docs/development/`, where that exists |
| status of the work | nothing in `docs/` |

Remove, merge and rework documentation wherever it no longer matches the code.
