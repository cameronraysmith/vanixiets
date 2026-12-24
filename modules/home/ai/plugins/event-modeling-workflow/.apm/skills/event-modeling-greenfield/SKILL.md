---
name: event-modeling-greenfield
description: Start 7-step Event Modeling from scratch with Qlerify for new domain discovery.
argument-hint: <domain-description>
disable-model-invocation: true
---
Guide a greenfield Event Modeling session using the 7-step methodology with Qlerify.

Before starting, load the skills for the parts the session needs: `preferences-event-modeling` (Qlerify 7-step methodology, and what the model puts into the Lean specification), `spec-anchored-architecture` (how that specification is kept), `preferences-domain-modeling` (DDD aggregates, Decider pattern), `preferences-bounded-context-design` (context mapping), `preferences-event-sourcing` (CQRS, state reconstruction), `preferences-railway-oriented-programming` (Result types, validation workflows), and `preferences-algebraic-laws` (property-based testing).

## Workflow

### Phase 1: Context Gathering

If no $ARGUMENTS provided, ask the user to describe:
1. The domain or business capability being modeled
2. Primary actors/roles involved
3. Key workflows or processes to capture
4. Any known bounded context boundaries

If $ARGUMENTS provided, use that as the domain description.

### Phase 2: Step 1 Brainstorming

Generate a Qlerify AI prompt for the user based on their domain description.
The prompt should enumerate key events in chronological order and identify actors.

Example format:
```
Model the [domain] workflow. Include the following events:
1. [Event in past tense]
2. [Event in past tense]
...
Actors involved: [Actor1], [Actor2], Automation
```

### Phase 3: Steps 2-7 Guidance

After Step 1 generation, guide the user through:
- Step 2 (The Plot): Verify swimlanes represent actors only, not systems
- Step 3 (Storyboard): Design form fields for each command
- Step 4 (Identify Inputs): Validate command naming matches domain language
- Step 5 (Identify Outputs): Define read models as decision-context information
- Step 6 (Conway's Law): Assign bounded contexts to aggregate roots
- Step 7 (Elaborate Scenarios): Write Given-When-Then for critical behaviors

### Phase 4: Artifacts

Produce the event model as a Lean specification that type-checks, written by hand from the Qlerify export where Qlerify was used:
- Actors, commands, events, refusals and read models as types and functions, with a namespace or module for each bounded context
- The workflows as named lists of steps, saying who gives which command
- The GWT scenarios as checked examples

Code comes after the specification and is written from it; guide toward the Decider pattern and toward tests that run both on the same scenarios.

## User Input

$ARGUMENTS
