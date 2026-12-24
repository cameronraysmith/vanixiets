---
name: event-modeling-qlerify-session
description: Guide interactive Qlerify session with browser integration for collaborative event modeling.
argument-hint: "[step-number]"
disable-model-invocation: true
---
Guide an interactive Event Modeling session with Qlerify open in the browser.

Before starting, load the skills for the parts the session needs: `preferences-event-modeling` (Qlerify 7-step methodology, and what the model puts into the Lean specification), `spec-anchored-architecture` (how that specification is kept), `preferences-domain-modeling` (DDD aggregates), `preferences-bounded-context-design`, and `preferences-event-sourcing` (CQRS).

This command assumes the user has Qlerify open in a browser that you can control.
Without such control, ask the user for screenshots and tell them what to change.

## Prerequisites

1. Qlerify workflow open in a browser tab
2. A tool that controls the user's own, logged-in browser
3. User logged into Qlerify with appropriate workspace access

## Workflow

### Initial Context

Find the Qlerify tab among the user's open tabs.
Take a screenshot to understand current workflow state.
Identify which step of the 7-step process the user is currently on.

### Step-Specific Guidance

If $ARGUMENTS specifies a step number (1-7), focus on that step.
Otherwise, assess current state and recommend next actions.

**Step 1 - Brainstorming**:
- Review generated events for completeness
- Suggest missing events based on workflow gaps
- Validate event naming (past tense)

**Step 2 - The Plot**:
- Verify swimlanes represent actors (Guest, Manager, Automation), not systems
- Check temporal ordering tells coherent narrative
- Identify events that should be moved between lanes

**Step 3 - Storyboard**:
- Review command field schemas
- Suggest field ordering for natural form flow
- Identify missing required fields

**Step 4 - Identify Inputs**:
- Validate command naming matches ubiquitous language
- Check imperative mood (RegisterAccount not AccountRegistration)

**Step 5 - Identify Outputs**:
- Review read model definitions
- Ensure read models show information needed for decision-making
- Identify missing read models

**Step 6 - Conway's Law**:
- Review bounded context assignments
- Suggest context groupings based on aggregate relationships
- Identify potential context boundary issues

**Step 7 - Elaborate Scenarios**:
- Review GWT scenarios for coverage
- Suggest missing edge case scenarios
- Validate Given-When-Then structure

### Interactive Actions

Use browser automation to:
- Navigate between workflow views (User Story Map, Domain Model, Entities)
- Take screenshots at each step for documentation
- Read current state from accessibility tree

### After the session

Write the model into the project's Lean specification by hand from the Qlerify export, and type-check it.

## User Input

$ARGUMENTS
