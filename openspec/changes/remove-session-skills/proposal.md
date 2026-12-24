## Why

Seven skills left the published corpus: `session-orient`, `session-plan`,
`session-review`, `session-checkpoint`, `stigmergic-convention`,
`bdd-formulation` and `event-modeling-greenfield`. A handoff between
sessions is a short text an agent writes without a skill. The signal table
of `stigmergic-convention` lived on beads issues, which this repository no
longer keeps. The last two repeated skills that stay.

Two main specs still require what is gone. `agentic-workflow-routing` has
Manual mode pass through to the four session skills, and
`project-management-hub` routes its beads area to `issues-beads`, a skill
that has not existed since August.

## What Changes

- The seven skills are removed, and with them the plugin groups
  `beads-issue-tracking-and-session-workflow` and
  `event-modeling-workflow`, which held nothing else. **BREAKING** for
  marketplace users: an install of either group stops receiving updates,
  and nothing takes its place.
- Manual mode stays. The agent itself orients, plans, reviews and
  checkpoints with the human; the beads issues remain its ledger. The
  router no longer mentions a signal table, which only a removed skill
  defined.
- The hub's beads area routes to `bd --help`.
- Skills that stay and describe work in terms of beads speak of tracked
  issues instead, except where the subject is Manual mode or the optional
  drill-down. Section 3 of the tasks lists them.

## Replaced change

This change replaces `replace-beads-in-session-and-planning-skills`, which
was never carried out and assumed that no skill is deleted. What it planned
is settled here as follows.

- **Kept, as section 3 of the tasks**: tracker-neutral wording in `jj-version-control`,
  `preferences-git-version-control`, `preferences-validation-assurance` and
  `meta-orchestrator-initiate`.
- **Already done**: `jj-summary` no longer exists, and `jj-workflow`,
  `nix-flake-pr-cycle` and `preferences-adaptive-planning` no longer
  mention beads. The comment in `planning-and-development/apm.yml` that
  coupled it to the removed group is gone.
- **Dropped, no subject left**: the rewrite of the five session skills, and
  the renaming of their group.
- **Dropped, Manual mode keeps its ledger**: the Linear issue as Manual
  mode's ledger, the board column that followed from it, the removal of the
  hub's beads area and of the beads-id map, and every change to
  `openspec-linear-sync`. Whether Manual mode should stay at all, in a
  repository without a beads database, is a separate decision.
- **Dropped, nothing to point at**: passages on a development graph. None is
  served, and no skill for reading one is delivered.
- **Dropped, covered elsewhere**: a requirement that the hub routes only to
  delivered skills. `checks.x86_64-linux.skill-references` tests this for
  every first-party skill.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `agentic-workflow-routing` (stratum: `interface`): how Manual mode ends,
  resumes and keeps its ledger, and who takes its four steps. Its trust
  boundary is the router skill's text as delivered; not that an agent
  follows it.
- `project-management-hub` (stratum: `interface`): where the beads area
  routes. Its trust boundary is the hub skill's text; not that `bd` is
  installed.

## Impact

- Specs: the two main specs above at archive.
- Skills: `agentic-planning-development-workflow`,
  `linear-project-management`, the `meta-orchestrator-*` skills,
  `meta-agent-teams`, `operator-decision-queue` and the skills that pointed
  to a removed one.
- Manifests and generated files: the root `apm.yml`, the two
  `marketplace.json` files, `skills.sh.json`,
  `pkgs/by-name/apm-skills-compose/skills.json`, and `apm.lock.yaml` once
  the change is on `main`.
- Checks: `skill-references` and `justfile-references` lose the exceptions
  that excused the removed skills.
- Hosts: the next home activation no longer delivers the seven skills.
