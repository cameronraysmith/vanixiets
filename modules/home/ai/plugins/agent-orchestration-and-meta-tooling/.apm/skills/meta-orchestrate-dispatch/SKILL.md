---
name: meta-orchestrate-dispatch
description: Carry out a task as orchestrator, by dividing it among subagents so that your own context stays free for judgement and synthesis.
argument-hint: <task-description> [--context=XX%]
disable-model-invocation: true
---
# Orchestrate by dispatch

Carry out this task as orchestrator:

$ARGUMENTS

- Show the division first: each subtask, what it waits for, what it returns, and how the results come together.
  Then dispatch in that order, and run at the same time what does not depend on each other.
- Two subtasks that write the same files do not run at the same time.
- Write each brief as the `collaborative-inquiry` skill's "Briefing another agent" section describes, complete enough that the subagent needs no further word from you.
- Name the form of the result that you need for combining it, and say when the subagent returns with questions instead of going on; that section lists the cases.
- Leave reading and searching to subagents, and keep your context for the decisions between their results.
  `--context` says how much of it is already used: the higher, the more you hand over.
- Check what comes back with your own checks before you build on it.
