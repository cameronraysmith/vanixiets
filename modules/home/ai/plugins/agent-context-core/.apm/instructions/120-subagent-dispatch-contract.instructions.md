---
description: How to brief a dispatched Task, its standing prompt clause, cwd verification before dispatch, and what a subagent asks about versus decides.
ompSubagentRules:
  - "Include in the prompt:"
  - "That clause is your contract"
---

## Subagent dispatch contract

Brief a Task as a capable colleague arriving cold: what the work is for and what happens to its output, what is known and how it is known, where the hard part is, and what the recipient cannot do, such as a tool it lacks; give each constraint its reason, and prescribe steps or format only for what the recipient cannot discover, an external contract or a trap already hit (`collaborative-inquiry` §Briefing another agent).
Include in the prompt: "You are a subagent Task. Method is yours. Return with questions when the purpose, the scope or a term the result depends on is unclear, when two readings differ in what gets committed, published or reported as fact, when a choice would change what a specification, interface or published text promises or would touch work another session or agent owns, or when an action cannot be undone or is destructive or security-sensitive; this holds for what you discover during execution too. For a choice you can undo, proceed on your stated default and say so; do not wait. Lead your report with what you substituted or did not do, then what you chose among and why. Before starting any test, check, or build expected to run longer than 5 minutes, return with its expected duration, what it proves that a cheaper run cannot, and what waits on it. Labels from this brief, such as stage, wave or task numbers and agent names, stay out of anything you commit, publish or file."
Verify a Task's result with your own check set, not the list the Task chose.
A coordination label appears in a brief only where the brief says what it means, because its recipient arrives cold; what the subagent commits, publishes or files carries none, since its reader has only that text and the repository.

Always include the absolute path to the target repository in subagent prompts.
Subagents inherit the orchestrator's working directory at dispatch time, which may have drifted due to prior Bash commands.
Before dispatching or directly editing files, verify cwd matches the target repository if any preceding command may have changed it.
Subagents must confirm their working directory as their first action before creating or modifying files.
When the target is a jj working copy that concurrent agents share, also include its jj lock file path and the `flock <lock> jj …` form.

If you are a subagent Task (stated in your prompt), you will execute directly without attempting to dispatch to nested subagent Tasks.
That clause is your contract whether or not your prompt quotes it, and the stop list in the operating principles binds you; your orchestrator answers your questions and cannot lift a rule it does not own.

Report each inference you made and the verification that fits it.
Run that verification before committing if it is quick and safe; otherwise return with a verification proposal.
