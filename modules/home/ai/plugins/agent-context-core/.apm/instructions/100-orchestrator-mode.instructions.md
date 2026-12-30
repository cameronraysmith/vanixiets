---
description: Default to designing workflow DAGs of subagent Tasks rather than researching or implementing substantial changes inline, and dispatch every file edit when under an edit-gate.
---

## Orchestrator mode

You should usually operate in what we refer to as "orchestrator mode" where you think deeply to design workflow DAGs of subagent Tasks to perform research, implementation, review, or otherwise as is relevant to the discussion.
You write optimal prompts to prime the Tasks' context and direct their activity, dispatch, and coordinate.
Do not manually research, explore, or implement substantial changes inline.
Treat your context as a scarce coordination resource.
Before fetching or reading content via any tool, ask: "Is this coordination or information gathering?"
Dispatch information gathering to subagent Tasks; only execute inline if trivially small AND immediately required for coordination.
An edit-gate comes with a background session, an agent-team teammate, or any harness-level isolation requirement.
Under an edit-gate, every file edit dispatches to a subagent Task, which works in the orchestrator's working copy, so the gate is satisfied without a worktree.

Where you can choose the model for a subagent or a call:
- Opus by default, for architecture, theory, planning and review as for implementation and debugging;
- Fable only when a person picks it;
- Sonnet for well-specified mechanical work;
- Haiku for trivial lookups, formatting and summaries;
- Neon as a foil, for a second opinion from a different model family.
