## 1. Remove the skills

- [x] 1.1 Move what was particular in the seven skills into `bdd-gherkin-formulation`, `preferences-validation-assurance`, `preferences-adaptive-planning`, `preferences-documentation` and `operator-decision-queue` — verify: `rg -n 'has no .Rule:. yet' modules/home/ai/plugins/testing-and-quality/.apm/skills/bdd-gherkin-formulation/SKILL.md` and `rg -n 'no stronger than the weakest claim' modules/home/ai/plugins/preferences-operations-and-reliability/.apm/skills/preferences-validation-assurance/SKILL.md` each find a line.
- [x] 1.2 Delete the groups `beads-issue-tracking-and-session-workflow` and `event-modeling-workflow` and the skill `bdd-formulation`, and take both groups out of the root `apm.yml` — verify: the three directories do not exist, and `rg -n 'beads-issue-tracking|event-modeling-workflow' apm.yml` finds nothing.
- [x] 1.3 Remove the exceptions for the removed skills from `modules/checks/skill-references.nix` and `modules/checks/justfile-references.nix` — verify: `rg -n 'issues-beads|stigmergic' modules/checks` finds nothing.
- [x] 1.4 Correct the counts in the plugins `README.md` and the marketplace guide — verify: `fd --hidden SKILL.md modules/home/ai/plugins/*/.apm/skills` lists as many files as both texts state.

## 2. State the remaining skills without them

- [x] 2.1 `agentic-planning-development-workflow`: describe Manual mode's four steps as the agent's own work and drop the signal table — verify: `rg -n 'session-(orient|plan|review|checkpoint)|stigmergic' modules/home/ai/plugins/planning-and-development --hidden` finds nothing.
- [x] 2.2 `linear-project-management`: route the beads area to `bd --help` — verify: `rg -n 'bd --help' modules/home/ai/plugins/planning-and-development/.apm/skills/linear-project-management/references/beads-overview.md` finds the line.
- [x] 2.3 Replace every other pointer to a removed skill, with a handoff note where the orchestrator skills named a session skill — verify: `rg --hidden -n 'session-(orient|plan|review|checkpoint)\b|stigmergic-convention|bdd-formulation|event-modeling-greenfield' modules/home/ai/plugins` finds nothing.

## 3. Speak of tracked issues in the skills that stay

- [x] 3.1 `jj-version-control/SKILL.md`: describe the diamond workflow for a tracked epic, name bookmarks after the tracker's key, close the tracked issue in words, and drop `bd dolt push` — verify: `rg -n -i '\bbd\b|beads?\b|dolt'` on the file finds nothing.
- [x] 3.2 `jj-version-control/diamond-workflow.md` and `tiered-ceremony.md`: the same, with the mapping table's lattice column unchanged — verify: `rg -n -i '\bbd\b|beads?\b|dolt'` on both files finds nothing.
- [x] 3.3 `preferences-git-version-control/01-git-native-mode.md` and `03-jj-mode.md`: speak of tracked issues instead of `bd` commands, and drop `bd` from the subagent prompt — verify: `rg -n -i '\bbd\b|beads?\b'` on both files finds nothing.
- [x] 3.4 `preferences-validation-assurance/SKILL.md`: "The beads issue graph can say" becomes "The issue tracker can say" — verify: `rg -n -i 'beads'` on the file finds nothing.
- [x] 3.5 `meta-orchestrator-initiate/01-discipline-and-cycle-patterns.md`: "beads-seeded epic" becomes "epic with tracked issues" — verify: `rg -n -i 'beads'` on the file finds nothing.

## 4. Generated files

- [x] 4.1 Regenerate the two `marketplace.json` files and `skills.sh.json` with `just agents marketplace` — verify: `checks.x86_64-linux.skills-marketplace-drift` and `checks.x86_64-linux.skills-cli-discovery` build.
- [x] 4.2 Regenerate `pkgs/by-name/apm-skills-compose/skills.json` with `just agents skills-index` — verify: `checks.x86_64-linux.package-apm-skills-compose` builds.
- [x] 4.3 Once the change is on `main`, refresh `apm.lock.yaml` with `just agents relock` — verify: `rg -n 'beads-issue-tracking|event-modeling-workflow' apm.lock.yaml` finds nothing.

## Integration Verification

- [ ] 5.1 No first-party skill names a skill that is not delivered — verify: `checks.x86_64-linux.skill-references` and `checks.x86_64-linux.justfile-references` build.
- [x] 5.2 The change is well-formed — verify: `openspec validate remove-session-skills --strict` passes.
- [ ] 5.3 The main specs hold after archive — verify: `openspec validate --specs --strict` passes, and the rows of both specs in `packages/docs/src/content/docs/development/traceability/satisfaction.md` are regenerated.
