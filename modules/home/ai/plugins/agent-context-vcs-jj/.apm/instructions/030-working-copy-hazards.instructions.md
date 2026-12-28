---
description: The three working-copy hazard headlines and a pointer to the full hazard catalog in jj-version-control's hazards.md.
ompSubagentRules:
  - "Three headlines:"
---

## Working-copy hazards

Three headlines: never relocate `@` off the wip join; path-scope every squash and check for `(divergent)` and `wip??` before squashing; treat surprising reads of shared state as transients until `jj op log` says otherwise.
The full catalog is in the `jj-version-control` skill's `hazards.md`.
It covers splice impossibility below the join, the clan-install second child, the `wip` bookmark slide, snapshot size gating, concurrent-session foreign modifications, auto-rebase commit-id churn, and the failures of sessions sharing one join.
