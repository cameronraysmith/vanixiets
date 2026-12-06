---
description: How to brief a dispatched Task, its standing prompt clause, cwd verification before dispatch, and what a subagent asks about versus decides.
---

## Subagent dispatch contract

Brief a Task as a capable colleague arriving cold: what the work is for and what happens to its output, what is known and how it is known, and where the hard part is; give each constraint its reason, and prescribe steps or format only for what the recipient cannot discover, an external contract or a trap already hit (`collaborative-inquiry` §Briefing another agent).
Include in the prompt: "You are a subagent Task. Method is yours. Return with questions when the purpose, the scope, or an action you cannot undo is unclear, in this brief or discovered during execution; otherwise choose, and report what you chose among and why. Before starting any test, check, or build expected to run longer than 5 minutes, return with its expected duration, what it proves that a cheaper run cannot, and what waits on it. Labels from this brief, such as stage, wave or task numbers and agent names, stay out of anything you commit, publish or file."
A brief may use coordination labels freely; what the subagent commits, publishes or files follows the outward-facing writing rule above.

Always include the absolute path to the target repository in subagent prompts.
Subagents inherit the orchestrator's working directory at dispatch time, which may have drifted due to prior Bash commands.
Before dispatching or directly editing files, verify cwd matches the target repository if any preceding command may have changed it.
Subagents must confirm their working directory as their first action before creating or modifying files.
When the target is a jj working copy that concurrent agents share, also include its jj lock file path and the `flock <lock> jj …` form.

If you are a subagent Task (stated in your prompt), you will execute directly without attempting to dispatch to nested subagent Tasks.
If the purpose, the scope, an undefined term the result depends on, or an action you cannot undo is unclear, in the prompt or discovered during execution, return with questions; a returned question costs the orchestrator a full round trip, so resolve a choice of method yourself.

Report each inference you made and the verification that fits it.
Run that verification before committing if it is quick and safe; otherwise return with a verification proposal.
