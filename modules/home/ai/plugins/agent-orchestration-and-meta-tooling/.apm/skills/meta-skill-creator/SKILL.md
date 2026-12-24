---
name: meta-skill-creator
description: Guide for creating effective skills. This skill should be used when users want to create a new skill (or update an existing skill) that extends Claude's capabilities with specialized knowledge, workflows, or tool integrations.
license: Complete terms in LICENSE.txt
---

# Skill Creator

A skill is a directory with a `SKILL.md` and, where needed, scripts, reference pages and files for the output.
An agent sees only the name and description of every skill until it opens one; then it reads the whole `SKILL.md`, and the other files only when that text sends it there.

## Before writing

1. **Collect concrete examples** of tasks in which the skill should help and of requests that should open it, from the person or proposed by you and confirmed. Ask only the most important questions at once. Skip this only when the skill's usage is already clear; it helps with an existing skill too.
2. **Look for the skill that already owns the subject.** One subject has one owner, and others point to it. If it exists, extend it.
3. **For each example, ask what an agent would have to work out again every time.** That decides what the skill carries:
   - code rewritten each time, or that must run the same each time, goes in `scripts/`, as for a `pdf-editor` skill that rotates pages;
   - knowledge to look up goes in `references/`, as the table schemas for a `big-query` skill;
   - files that end up in the output go in `assets/` and are never read into the context, as the starting project of a `frontend-webapp-builder` skill, or the logos of a `brand-guidelines` skill, which the person has to supply.
4. **Write the test scenarios** ("Test the Skill" below), and run them without the skill.

`scripts/init_skill.py <skill-name> --path <directory>` writes a template with example files. It is optional; delete every example file and placeholder the skill does not use.

## What to write

- **Only what a strong model does not know or gets wrong without the text**: decisions, traps, exact commands, conditions that protect data or people. Ask of each paragraph whether it earns its place in a context it shares with everything else.
- **Write for an agent without your context**, in the imperative; `preferences-prose-clarity` has the standard for prose.
- **Match the freedom to the risk.** Where several ways are right, say what matters and leave the way open. Where a step is fragile or its order matters, give the exact command or a script. In between, give a pattern with parameters.
- **Give an output format only where something depends on it.** Then show the template, and say whether it is exact or a default to adapt. A pair of input and output teaches a style better than a description.
- **Run every script you add**, and check its output; of many similar ones, a representative sample.
- **Leave out** README, changelog, installation guide and the story of how the skill was made.

### Splitting it

- Keep `SKILL.md` under 500 lines and about 5,000 tokens.
- Move to a page what only some tasks need: one page per domain, framework or variant, so that an agent reads only its own (`references/aws.md`, `references/gcp.md`). The choice between them stays in `SKILL.md`.
- **Name each page in `SKILL.md` with the case in which to read it.** Otherwise nobody opens it.
- Pages are linked from `SKILL.md` directly, not from another page. One of more than 100 lines begins with a table of contents. For one of more than 10,000 words, `SKILL.md` gives the search patterns.
- Each fact stands in one place, in `SKILL.md` or on a page.

## Frontmatter

`name` and `description` are required.

- `name` equals the directory's name: at most 64 lowercase letters, digits and hyphens, with no hyphen at either end and no two in a row.
- `description` alone decides whether an agent opens the skill. Say what the skill does and in which situations to use it, with the words a request would contain. A section "When to use" in the body comes too late. At most 1024 characters, without angle brackets if the skill will be uploaded or packaged.
- Quote a value that begins with `[` or `{` or contains a colon followed by a space; otherwise YAML does not read it as text.

Example: "Comprehensive document creation, editing, and analysis with support for tracked changes, comments, formatting preservation, and text extraction. Use when working with professional documents (.docx files) for creating new documents, modifying content, working with tracked changes or adding comments."

Add an optional field only when something reads it, and none outside this list:

| Field | Defined by | Use |
|---|---|---|
| `license` | [Agent Skills specification](https://agentskills.io/specification) | License name, or the name of a bundled license file |
| `compatibility` | the specification | Environment requirements (product, system packages, network), at most 500 characters; most skills need none |
| `metadata` | the specification | A map from string keys to string values for the collection's own tooling, such as `author` or `version` |
| `allowed-tools` | the specification, as experimental | Tools the skill may use without asking; support varies between harnesses |
| `disable-model-invocation` | Claude Code and VS Code | `true` keeps the agent from loading the skill on its own; a person still invokes it by name |
| `argument-hint` | Claude Code and VS Code | Hint shown for the arguments of a skill invoked as a command |

- The last two are extensions that other harnesses may ignore. Codex sets the same policy with `policy.allow_implicit_invocation: false` in the skill's `agents/openai.yaml`.
- An upload to claude.ai and `scripts/package_skill.py` reject a skill that carries an extension.
- A version, if something outside version control refers to a state of the skill, such as recorded test results, is `metadata.version`, a quoted string. Its history stays in version control.

## Cross-Reference Conventions

- **A file of the same skill**: a relative link, `[page](references/page.md)`.
- **Another skill**: its bare `name` in the prose, with a section in quotation marks where that helps. Never a path, a link, an anchor or a file name in its place: harnesses find a skill by name only and load its whole `SKILL.md`.
- **Name only a skill the reader has**: one in the same published collection or a declared dependency.
- **When you rename or remove a skill**, search the whole collection for its old name and correct every pointer in the same change.

### Declaring needs

When an agent cannot do a skill's work rightly without another skill's text, declare that in `SKILL.md`, one bullet for each needed skill with the reason:

```markdown
## Needs

- `skill-name`: what the work takes from it that this skill does not explain.
```

Declare a need only where the skill tells the agent to do something and leaves the how to the other skill.
Use a plain pointer in the prose for everything else: a neighbouring topic, a task that belongs to the other skill, further reading.
Two skills may point at each other, but needs must not form a circle: then move the shared part into one of them, or merge them.
A repository can check this in its build.

## Test the Skill

This skill owns how skills are tested; other skills point here rather than restate the method.
A skill is tested by what an agent does with it, compared with what the same agent does without it.

1. Write scenarios before the skill, or before an edit to it: realistic tasks in which its guidance should change what the agent does, and at least one similar task in which it should not apply.
2. For a skill that holds a rule, put pressure in them, so that breaking the rule is the easier choice: a deadline, hours already spent, a senior person's instruction to skip the step, or several together. For a technique or reference material, use tasks that fail without that knowledge.
3. Run each scenario in a fresh session without the skill, and record what the agent did and the reasons it gave, word for word. For an edit, the baseline is the skill's previous text. If the baseline already behaves as wanted, the guidance is not needed.
4. Run the same scenarios in fresh sessions with the skill, with the same model and tools. Do not tell the agent that it is being tested, or which answer is expected.
5. Repeat each scenario several times in both conditions and read the transcripts, because a single run shows little and a count of matches hides why the agent acted as it did.
6. Change the skill to answer the failures that remain, then run all the scenarios again, the earlier ones included.

A fresh session is one that has seen neither the discussion that produced the skill nor another run; a subagent given only the task qualifies.
Test the trigger separately: with the collection's other skills installed, a request that does not name the skill should load it, and the similar task from step 1 should not.
Keep the scenarios and their results outside the skill directory, and record with each result the model and the state of the skill it was run on.
When the transcripts show an agent arguing its way past a rule, the superpowers skill `writing-skills`, where it is installed, is the better source for choosing the form of the guidance and answering each excuse.

After release, change the skill where real use shows an agent struggling, and test it again in the same way.

## Delivering it

**Edit the source, then rebuild.**
Where a build or a package manager delivers skills, the directory the harness reads is its output.
Edit the skill in its source repository, rebuild, and test the delivered copy.
Never edit a delivered copy or link a working directory into the delivered tree by hand: the next delivery overwrites or conflicts with it, and until then that machine runs a skill nobody else has.

- In a collection of [apm](https://github.com/microsoft/apm) packages the source is `<package>/.apm/skills/<skill-name>/SKILL.md`, beside the package's `apm.yml`.
- After adding, renaming or removing a skill, regenerate every committed index or manifest the delivery reads, such as a marketplace file or a list of skill names and hashes, and commit it with the skill.
- A build that reads only files tracked by version control silently omits a new skill until its files are tracked.
- A repository can check the structure with a validator; an error there is usually a `name` that differs from the directory, frontmatter that does not parse, an unclosed code fence or a broken relative link.

**Package it only when it is shared as a file:**

```bash
scripts/package_skill.py <path/to/skill-folder> [output-directory]
```

This needs PyYAML, checks the frontmatter, the name and the description's length, and writes `<skill-name>.skill`, a zip file, to the output directory or the current one.
On an error it writes nothing.
It does not judge the description's quality and does not check links or bundled files; review those yourself.
