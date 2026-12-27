---
description: vanixiets agent skills and issue tracking, covering where a skill is edited and where work is tracked.
---

## Skills and issue tracking

The source of truth for every first-party skill is `modules/home/ai/plugins/<group>/.apm/skills/<skill>/SKILL.md`.
Skills are created and edited only as apm plugin packages under `modules/home/ai/plugins/<group>/.apm/skills/`, never in a top-level `skills/` directory or a harness's project skills folder.
The delivered `~/.claude/skills/<skill>/SKILL.md` is a read-only Nix store symlink, so edits belong in the plugins source in this repository.

Issue tracking for this repository runs through Linear and OpenSpec.
