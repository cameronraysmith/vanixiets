---
name: preferences-discovery-process
description: The eight steps from a business question to a specification, with what each step hands to the next and which skill does it. Load when starting a new project, taking over an existing system, or entering an unfamiliar domain, before design and implementation.
---

# Discovery process

This follows the [DDD Starter Modelling Process](https://github.com/ddd-crew/ddd-starter-modelling-process) in eight steps and adds what each one leaves behind for the Lean specification.
The steps are not a waterfall: expect to repeat steps 2 to 6 before step 7.

Skip discovery for a fix or a small feature in a domain whose model is current.
Domain experts take part throughout; what one developer or a language model writes alone is a draft for them to correct.

## The steps

### Step 1: Understand the business context

Settle why the system matters, who pays for it and what limits it, before asking what it does.

- Turn each goal around: what in the world would have to happen for it to fail although the system does what it should?
  This is the obstacle analysis of KAOS (van Lamsweerde), and each obstacle found is recorded as the violation of an assumption about the world.
- Begin the designation table: one row for each term, saying which phenomenon in the world it names, and whether the machine shares that phenomenon or it exists in the world only.

`preferences-requirements-engineering` owns both, and `ubiquitous-language` the record of each term.

### Step 2: Discover the domain

Find the events, commands, policies, aggregates and open questions with the people who do the work.
`preferences-collaborative-modeling` says what to insist on and what each note becomes.

### Step 3: Decompose into sub-domains

Group what changes together and obeys the same rules, along what the business does and not along technical layers.
Each sub-domain becomes a module with a public interface that hides its Deciders.
Where the same word changes its meaning, there is a boundary.

### Step 4: Strategize domain investment

Classify each sub-domain as core (what sets the business apart), supporting (needed, but no advantage) or generic (a solved problem).

| Class | Where effort goes |
|---|---|
| Core | The deepest modeling, and most of the promises that deserve a proof |
| Supporting | Wrapper types with checked constructors |
| Generic | A bought or existing component behind a thin typed interface |

The class guides the effort; it does not decide the rigor of everything in the sub-domain.
Each promise is decided on its own, by what tests cannot reach (`preferences-validation-assurance`).

### Step 5: Connect sub-domains

Follow the most important cases across the sub-domains, message by message, including the ones that fail midway.
Choose for each flow whether the parts react to each other's events or one process directs them; `preferences-event-sourcing` has that choice.

### Step 6: Organize teams and contexts

Decide the bounded contexts, who owns each, and the relationship between every two that touch.
`preferences-bounded-context-design` has the choice of relationship and the canvas.
Where teams cannot change soon, fit the contexts to them and record what was bent.

### Step 7: Formalize specifications

Write the result into the project's type-checked Lean specification (`spec-anchored-architecture`), by one of two ways:

- **Event Modeling** (`preferences-event-modeling`) when fields, screens, rules and scenarios have to be settled with others.
  It needs no EventStorming before it, though a board from step 2 can feed it.
- **Directly** from the notes, with `preferences-collaborative-modeling`, when they already answer those questions.

A specification that type-checks is not yet the right one.
It also has to bring about the requirement in the world as it is, which is the satisfaction argument of `preferences-requirements-engineering`.

### Step 8: Implement

Code is written from the specification (`preferences-domain-modeling`), and what it teaches is corrected in the specification first.

## Other ways in

| Situation | Way | Risk to guard against |
|---|---|---|
| The business side is understood | Begin with step 2 | Check that its goals are really known, not assumed |
| A system exists | Record its boundaries and data flows, then hold step 2 without looking at them, and compare | The old boundaries pass for the domain's |
| It is open whether the design can work technically | Try it in throwaway code after step 2 or 3 | The trial stays as the product; its code is discarded |
| Types help the conversation | Write them between the sessions | They pass for settled; they are provisional until the model stops changing |

When an existing system is to be replaced, ask experts about each rule found in its code before dropping it: a rule nobody mentioned may still be needed.

The domain goes on changing, so return to step 2 when the words of the experts and those of the code drift apart.
