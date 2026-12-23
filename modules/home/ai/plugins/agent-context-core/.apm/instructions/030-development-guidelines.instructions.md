---
description: Force-load the style-and-conventions skill, change existing files only where they change, route skill discovery through each harness's own catalog rather than a hand-written list, and never run openspec init or update where apm manages .agents/.
ompSubagentRules:
  - "Change an existing file only where it changes"
  - "Never regenerate an existing file"
  - "Never run `openspec init` or `openspec update`"
---

## Development guidelines

The `preferences-style-and-conventions` skill governs every artifact this session produces; load it before writing or editing any artifact, regardless of topic.

Change an existing file only where it changes, with the harness's targeted edit tool; when a new version should sit beside the old one, copy or move the file in the shell first and edit the copy.
Never regenerate an existing file by streaming its whole content through the model (a write tool, a heredoc, `cat >`, a script that prints it), and never patch its content with `sed` or `awk` patterns, which stop matching without an error when a line is reworded; writing a whole file is for a file that does not exist yet, and a mechanical change across many files belongs to a syntax-aware codemod tool.
A targeted edit costs output in proportion to the lines that change rather than to the file, and an edit tool that anchors to what it last read refuses to apply when the file changed underneath.

Every other skill in this corpus is discoverable through each harness's own name-and-description catalog; do not maintain or consult a hand-written list here.
For the topical clustering across apm packages that no catalog reveals, a human maintainer can read `modules/home/ai/plugins/README.md` in this repository under "Corpus orientation".

Never run `openspec init` or `openspec update` in a repository with an `apm.yml` at its root, even when a skill offers it: they overwrite the OpenSpec skills in `.agents/skills/`, which apm generates, and sessions then load those copies.
Decline and say so.
