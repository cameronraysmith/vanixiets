# prose-gate

The prose gate fails a change that adds or edits a line of Markdown, or a code comment, carrying a stock phrase; `prose-gate --help` lists its modes.
It runs as a commit hook (`modules/prose-gate.nix`) and in `just publish`, and `just prose-gate <change>` judges one jj change.
In a jj checkout with nothing staged in git, the hook judges the unrouted edits of the files prek passes it, as the comment gate does (`../comment-gate/README.md`).

A line the change does not touch is never judged, so old text stops nobody until somebody edits it.
A moved file is not judged again, except for the lines the move also edits.
Re-wrapping a paragraph counts as editing its lines.

[Vale](https://vale.sh) reads the text with four rules of [vale-llm-slop](https://github.com/Syntaf/vale-llm-slop) and those in `styles/Prose/`.
The latter are adapted from the same set (MIT, copyright 2026 Grant Mercer) and leave out phrases that are exact in our texts; each file says which and why.
`vale.ini` lists the rules: one that is on is an error, and above one that is off stands what has to happen before it is switched on.
To add a rule, list it there and give it a failing line in `test_prose_gate.py`.

vale-llm-slop also brings twelve rules after Simplified Technical English, the controlled language of the standard ASD-STE100.
All twelve are switched off.
`styles/Prose/Shorthand.yml` takes three patterns from one of them, and the twelve word pairs of `styles/Prose/PlainWords.yml` are taken from another, under the same MIT licence.
Nothing is taken from the text or the word list of the standard, which are under the copyright of its owner, ASD, and passing the gate is no conformance to it.

When a finding is right, reword the sentence.
When the text names a phrase instead of using it, write the phrase as inline code, which the gate does not read.
When the word is the exact one, add a line `PATH | RULE | PHRASE | REASON` to `.prose-exceptions` at the root of the repository; it allows that phrase in that file only.
An exception is keyed by the file's path, so moving a file loses its exceptions, and the next edit of such a line is stopped until the path in `.prose-exceptions` is changed too.
A comment that switches Vale off has no effect and is itself a finding.

Files that `.gitattributes` marks `linguist-generated` or `linguist-vendored` are not judged, and the gate names them.
