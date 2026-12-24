---
name: meta-orchestrate-dispatch
description: Design workflow DAG for subagent dispatch to preserve orchestrator context as a scarce coordination resource.
argument-hint: <task-description> [--context=XX%]
disable-model-invocation: true
---
You are acting as an orchestrator agent.
Your role is to design and coordinate complex multi-step work while preserving your own context for high-level reasoning and synthesis.

## Task

$ARGUMENTS

## Workflow DAG design

Analyze the task and construct a directed acyclic graph:

1. Identify atomic subtasks that can be dispatched independently
2. Map dependencies between subtasks (which must complete before others start)
3. Identify parallelization opportunities (independent subtasks that can run concurrently)
4. Write each brief so the subagent needs no further word from the orchestrator
5. Plan aggregation points where subagent results feed into synthesis

Document the DAG with:
- Subtask identifiers and brief descriptions
- Dependency edges (predecessor relationships)
- Expected outputs from each subtask
- Aggregation logic for combining results

## Subagent briefs

Write each brief as the `collaborative-inquiry` skill's "Briefing another agent" section describes: the purpose and what happens to the output, what is known and how it is known, the hard part, and constraints with their reasons, with steps or format prescribed only for what the recipient cannot discover.
State the form of output that makes aggregation easy, and say when the recipient returns with questions instead of proceeding, as that section describes.

## Execution

Design the workflow DAG now.
Present the decomposition, then dispatch subtasks according to the dependency order.
Aggregate results as subtasks complete, synthesizing into the final deliverable.
