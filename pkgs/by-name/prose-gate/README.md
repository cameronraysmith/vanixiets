# prose-gate

The prose gate fails a change whose new or changed Markdown or code comments break a rule for writing; `prose-gate --help` lists its modes.
It runs as a commit hook (`modules/prose-gate.nix`) and in `just publish`, and `just prose-gate <change>` judges one jj change.
In a jj checkout with nothing staged in git, the hook judges the unrouted edits of the files prek passes it, as the comment gate does (`../comment-gate/README.md`).

A finding stops a change when the sentence, list item or paragraph it names has a line that the change adds or edits.
Old text that nobody edits stops nobody.
A moved file is judged as new.
Code blocks, inline code, indented blocks in comments and the `description` in a file's front matter are not read.

## The shared copy

`kit/` is the directory `kit/prose-gate` of the repository `sciexp/orbifold` at commit `f63e3e6cf6240b54bebe7b3a62f17ac3140b6d78`, byte for byte.
It has the program, its test, the common list `rules.ini` and the rules in `styles/`, and `package.nix` builds it.
Two parts of it are not used here: its flake module `default.nix`, for which this repository has `modules/prose-gate.nix`, and its own build of uncomment, in place of which `package.nix` gives it our `uncomment-bin`.
Do not edit it: change the original, then copy the directory anew and write its commit and its tree here.

The git tree of both directories has to be `39f841710551339311833acfb00e7ede9fad53f9`.
The first command prints it for a commit of this repository, the second in a clone of the original:

```bash
git rev-parse <commit>:pkgs/by-name/prose-gate/kit
git rev-parse f63e3e6cf:kit/prose-gate
```

The rules come from [vale-llm-slop](https://github.com/Syntaf/vale-llm-slop) and [vale-ai-tells](https://github.com/tbhb/vale-ai-tells), both under the MIT licence; the package installs both licence files beside them.
[Vale](https://vale.sh) applies them.
Some rules follow Simplified Technical English, but take nothing from the text or the word list of the standard ASD-STE100, and passing the gate is no conformance to it.

## What this repository sets itself

- `.prose-rules` at the root changes the common list, one line for each rule: `RULE | error, warning, NO or max NUMBER | REASON`.
- `.gitattributes` leaves files out: those marked `linguist-generated` or `linguist-vendored`, and those with `-prose-gate`, such as old notes and closed OpenSpec changes.
  The gate names each file it leaves out.
- `.prose-exceptions` at the root allows one phrase in one file, with a line `PATH | RULE | PHRASE | REASON`.
  `RULE` has the name of its set, as in `Prose.Overused`.
  Moving the file loses its exceptions until the path is changed there too.

The gate reads all three in the commit it judges.
An agent does not add a line there to get its own text through: it rewrites the text, or asks the person who works with it.

When a finding is right, reword the sentence.
When the text names a phrase instead of using it, write the phrase as inline code.
When a rule is wrong for everybody, change the original of `kit/`.
A comment that switches Vale off has no effect and is itself a finding.

Commit messages are not judged, although the program can do it.
On fifty messages of `main` its rules for them were wrong in eight of ten findings: they object to `by hand` and take the index page of the docs for git's index.

## Findings in old text

`just prose-findings <commit>` prints every finding in the tree of a commit, with the commit that brought it, and then their number for each area.
It takes a few minutes and is no gate: it exits 0 however many it finds.
