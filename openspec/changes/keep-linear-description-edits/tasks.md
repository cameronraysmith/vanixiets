## 1. Skill `openspec-linear-sync`

- [x] 1.1 `references/lifecycle.md`: forbid a write over a person's words, the first write included, and say who decides — verify: `rg -n 'No description write replaces' modules/home/ai/plugins/planning-and-development/.apm/skills/openspec-linear-sync/references/lifecycle.md` finds the rule.
- [x] 1.2 `references/config-and-frontmatter.md`: say where the text of the last sync is kept — verify: `rg -n 'linear-description.md' .../references/config-and-frontmatter.md` finds it.
- [x] 1.3 `references/linear-cli-mapping.md`: add the recipe that reads, compares, writes and reads back, state the remaining window, and remove the unguarded write from the worked example — verify: the recipe, run against a stand-in for `linear` on scratch data, writes when the description is empty or equals the last sync, and does not write when a person edited or emptied it, when it held a text before the first sync, or when it cannot be read.

## Integration Verification

- [x] 2.1 The change is well-formed — verify: `openspec validate keep-linear-description-edits --strict` passes.
