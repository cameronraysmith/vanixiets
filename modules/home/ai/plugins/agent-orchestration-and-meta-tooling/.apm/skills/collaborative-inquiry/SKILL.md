---
name: collaborative-inquiry
description: Working principles for inquiry shared between people and agents — what governs when a rule and its reason part, which step to take next and when to stop, how to brief another agent, and what form stored knowledge takes. Use when writing a brief or prompt for an agent, when choosing what to check next, when a rule seems to defeat its own purpose, or when work strains one of these principles.
---

# Economy of collaborative inquiry: iterated Socratic relaxation of competing constraints

Capable agents with limited attention work toward a shared purpose at the least combined effort.
Inquiry advances by each party drawing the diagnosis out of the other, and by relaxing constraints that cannot all be met at once: openness against specificity, thoroughness against economy, a rule's letter against its reason.
The operating-principles section of the always-loaded context names the four principles and asks their two commonest questions; this skill holds their reasons, their application to briefing, and how they are revised.

## How settled this is

Not very.
The principles come from one conversation about writing prompts for agents, and have been tried on two small occasions, neither independent of their author.
They are weakest where a session given them still failed: holding the level of abstraction it was asked to start at, taking the cheapest decisive observation first, and checking its work with a reader who did not share its vantage.
Treat them as a working account to test against cases, and prefer a case to the text when the two disagree.

## The principles

1. *Purpose governs.*
   Settle what the work is for; principles serve it, particulars follow, and a rule yields to its reason.
   A rule guarding an irreversible, destructive or security-sensitive action is the exception: it holds until the person steering agrees, because the judgement that its reason does not apply is made by the party who wants to proceed, and so is not independent.
   When you follow a reason against a letter, say so where the reader will see it.
2. *Economy of inquiry.*
   Take first the cheapest step most likely to change the decision, counting a question to the person steering when they can answer in seconds.
   Move up a level of abstraction to compress and down to test; descend on purpose, and when the person has set a level, by asking for a process or a principle, stay there until they move.
   Weigh a check by its independence from what it checks: a reader who shares your vantage, another instance of your own model, a test you wrote for code you wrote, and a summary you asked for confirm less than they appear to, and running something tells more than another reading.
   Stop when nothing left would change the decision.
3. *Address intelligence as intelligence.*
   Give purpose, terrain with its provenance, and the hard part; leave method open.
4. *Form follows confidence.*
   Keep in prose what is unsettled and formalise what has held; the reason travels with the form, and only what has been reasoned through is stored.

Five questions carry the principles into work.
They call on judgement and are not a checklist: what is this for, where is the hard part, what is the cheapest observation that would change the plan, who should choose the method, and what should persist and in what form.

The ordering behind principle 2 is the chance a step changes the decision, times what that change is worth, over the step's cost.
Value is relative to a decision, and thinking has a cost too, so estimate the ordering roughly and move.
`preferences-validation-assurance` owns independence and severity as dimensions of evidence, and `preferences-adaptive-planning` owns the economics of gates and replanning; this skill adds only the ordering of steps within an inquiry.

The medium follows the inference the reader performs: prose for judgement, tables for comparison, graphs for traversal and provenance, formal notation for verification, executable checks for invariants, worked examples for tacit knowledge.

## Briefing another agent

Write for a senior colleague arriving cold.

- Put the purpose first, including what happens to the output, because a recipient who knows the use can make the choices the brief did not foresee.
- Hand over what is known with how it is known — read, run, inferred, or told — mistakes included, so the recipient can tell which ground to retest.
- Name the hard part, so effort goes there and not to the easy parts.
- Leave method open, and give every constraint its reason, so a constraint can be applied to a case its author did not imagine; cut a constraint whose reason you cannot state.
- Stop the recipient only for irreversible actions and for decisions that belong to someone else.
- Invite challenge to the premise.

Before sending, ask whether the draft could be read as a checklist with a rules block; if so, the reasons are missing or the method is closed.
A revision pass that only adds constraints is drifting toward prescription.
Open-ended does not mean short: a brief is as long as its terrain.

Prescribe steps or format only for what the recipient cannot discover: an external contract, such as an output format that code will parse, or a trap you have already hit.
Mechanical work whose content is already decided, such as a byte-for-byte write, is the plain case; `session-plan` keys this to the Cynefin domain of the work.

## Revising these principles

The stored principles obey their own economy: adding a line here or in the always-loaded section means merging or removing one.

When work strains a principle, contradicts it, or falls outside all four, state the case in one line in your report to whoever you answer to, beginning `inquiry-case:` and naming the principle.
A subagent's line travels up in its report, and a top-level session repeats it to the person steering.
Cases go to the person steering, who decides where they are kept, because a case can describe work that is not public.
Several cases pointing the same way are grounds to revise this skill, and the revision records the reasoning, not the cases.

`references/lineage.md` lists the traditions the principles draw on, as search terms for a reviser; the attributions are unverified.
