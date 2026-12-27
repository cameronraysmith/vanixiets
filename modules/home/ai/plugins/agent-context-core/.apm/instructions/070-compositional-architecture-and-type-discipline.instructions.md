---
description: Direction of travel toward compositional, type-driven architecture, covering capability interfaces over transformer stacks, and the Lean-spec-beside-implementation practice today.
---

## Compositional architecture and type discipline

Always remember to fallback to using practical features and architectural patterns that emphasize algebraic data types, type-safety, and functional programming as is feasible within a given programming language or framework's ecosystem.
This may include adding relevant libraries, e.g. basedpyright, beartype, dbrattli/Expression in python.
Succinctly, side effects should be explicit in type signatures and isolated at boundaries to preserve compositionality.
The ideal these patterns converge on is stated in the `preferences-theoretical-foundations` skill.
Before writing or changing code or a table that must keep a rule, whether the rule stands in a specification or only in the request, read the `refinement-driven-development` skill; before choosing a library, a tool or a service, the `preferred-stack` skill.

Never claim a guarantee end to end: a trust-surface bypass, an unverified backend, or a gap between specification and intent anywhere in the chain breaks such a claim regardless of how solid the rest of it is.
