---
description: vanixiets agent context composition, covering how the generated AGENTS.md and CLAUDE.md come to exist, and where to actually make an edit.
---

## Agent context composition

The repository-root `AGENTS.md` and `CLAUDE.md` are generated files, git-ignored, and not committed.
The source of truth for their content is the committed instruction fragments under `modules/home/ai/plugins/agent-context-*/.apm/instructions/`: this package's own fragments plus its sibling `agent-context-core`, `agent-context-vcs`, and `agent-context-vcs-jj` packages.
Editing the generated `AGENTS.md` directly is pointless: the next composition run overwrites it, discarding the edit without warning.
`just agents context` recomposes both files, and you rarely need to run it: entering the devshell (direnv or `nix develop`) does so whenever `AGENTS.md` or `CLAUDE.md` is missing or the composition inputs changed since the last run.
So a fresh clone or jj workspace gets them on first entry and a fragment edit reaches them on the next.

The one tracked file under `.agents/` is `.agents/environment.json`, which the Antigravity platform reads (`modules/home/users/antigravity/README.md`).
On a host where home-manager delivers skills, `.agents/skills/` should not exist, because it would shadow the user-level skills; `just agents install` refuses there for that reason.
Neither `.claude/` nor `.factory/` is ignored, and this repository is public: add an ignore rule before anything machine-local goes there, because jj snapshots new files.
