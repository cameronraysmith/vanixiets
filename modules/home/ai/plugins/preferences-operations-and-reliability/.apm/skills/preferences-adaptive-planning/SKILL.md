---
name: preferences-adaptive-planning
description: >
  Working rules for planning work that agents carry out: how far ahead and how finely to plan, how much ready work to keep, where to place validation gates, when to replan, and the queue economics behind limits on work in progress.
  Load when deciding planning depth, buffer size, gate placement or replanning, when ranking work by cost of delay, or when agents wait for work or plans go stale.
---

# Adaptive planning

What counts is validated work per unit of time.
Work that is implemented but not validated is inventory: it may still have to be thrown away.

The numbers below are starting points and not measured limits; adjust them to what the project shows.

## Plan at three resolutions

| Horizon | Scope | Granularity | Accuracy | Replan on |
|---|---|---|---|---|
| Strategic | All remaining scope | Milestones | ±4x | A changed specification, a finished milestone |
| Tactical | The next one or two milestones | Features and the contracts between them | ±1.5x | Each planning round |
| Operational | The work about to start | Single items with acceptance criteria | More than 90% survive validation | Each validation gate |

Plan finely only what is about to start.
Commit to less than you have planned, then look at the actual state and plan again from there.

- **Planning is the bottleneck** when agents wait for work: more agents add nothing, and planning deeper does not help either, because distant items go stale. Make planning faster or more accurate.
- **Agents are the bottleneck** when ready work piles up: plan only as deep as keeps them supplied.

## Depth follows how knowable the work is

Classify each item by its Cynefin domain, not the project as a whole; the same work can be clear to one team and complex to another.

| Domain | How to plan |
|---|---|
| Clear: a known pattern | Fully, far ahead |
| Complicated: analysis gives the answer | With expertise, then verify the plan |
| Complex: only trying shows it | Only a time-boxed probe, early, because its result changes the rest |
| Chaotic: an incident | Stabilize first, plan afterwards |

## Queue economics

- **Work in progress is inventory** with a carrying cost: plans go stale, and unintegrated work hides conflicts.
- **Little's law:** average work in progress = arrival rate × average time in the system. Fewer open items mean shorter waiting at the same throughput.
- **Utilization:** keep 70–85% of capacity busy, not 100%, because waiting time grows without limit as utilization approaches 100%. This holds for whatever is scarce, which is often the person who decides or the shared build machines and not the agents.
- **Batch size:** weigh the overhead of each planning or validation round against staleness and integration risk. The cheaper implementation becomes, the smaller the best batch.
- **Cost of delay** ranks the work: Weighted Shortest Job First takes the item with the highest cost of delay per unit of effort.

## How much ready work to keep

Keep about as many ready, unblocked items as the agents finish between two planning rounds, and a margin for uneven planning:

ready items ≈ items finished per hour × hours between planning rounds × (1 + coefficient of variation of the planning rate)

Without data, take 0.5 for the variation.
Agents that wait show that the buffer is too small, items that go stale before anyone takes them that it is too large.

## Where to place validation gates

Verification asks of each item whether it matches its plan, and runs with the item.
Validation asks whether the assembled parts meet the specification, and needs a gate.

- Place gates where several independent lines of work merge; the converge phase in `jj-version-control` is such a point.
- Add a gate when the rework to be expected since the last one would cost more than the gate. That means more gates early and in complex work, and fewer in clear work.
- Before the work starts, check the plan itself: every requirement leads to at least one item, no two acceptance criteria contradict each other, and the dependencies have no cycle.
- Where the claim needs it, plan the work that produces evidence as items of their own; `preferences-validation-assurance` has the levels of confidence and what each requires.

## When to replan

Replan at a validation gate, when the specification changes, or when the work has surprised you enough.

Score each finished item's surprise, its deviation from the plan, between 0 and 1, and replan when the sum exceeds θ × N, where N is the number of items that feed the gate.
Without the factor N, a gate with many inputs triggers on small deviations alone.
The risk that many parts do not fit together is a matter for the integration tests at the gate, not for this sum.
Begin by replanning at every gate, and set θ from experience, lower for complex work than for clear work.

## When the method itself is wrong

A way of planning that yields the same plan whether or not its assumptions hold tells you nothing.
If surprises keep coming, or always in the same direction, stop and say so, and propose a change to the process instead of planning once more in the same way.
The signs to look for are the double-loop triggers in `preferences-validation-assurance`.

## What to watch

| Quantity | Aim |
|---|---|
| Planned items that pass validation without rework | More than 90% |
| Finished work that needs revision after validation | Less than 10% |
| Time from start to finish of an item | Stable or falling |
| Gates passed at the first attempt | Rising |
| Longest chain of dependencies | Known, because it bounds how soon the work can end |
