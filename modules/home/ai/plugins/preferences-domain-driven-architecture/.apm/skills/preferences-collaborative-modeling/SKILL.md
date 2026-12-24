---
name: preferences-collaborative-modeling
description: The step from workshop notes to types, covering how the sticky notes of EventStorming, the stories of Domain Storytelling and the cards of Example Mapping become events, commands, refusals, aggregates and tests in the specification. Load when preparing a modeling workshop with domain experts, or when turning its results into a specification.
---

# Collaborative modeling

EventStorming, Domain Storytelling and Example Mapping get the knowledge of domain experts onto a wall.
This skill says what to bring home from there and what it becomes.

- **EventStorming** for breadth: the events of a whole domain or process, and where people disagree.
- **Domain Storytelling** for depth: who does what with which document in one concrete case.
- **Example Mapping** for one rule or story, before it is implemented.
- **Event Modeling** (`preferences-event-modeling`) once fields, rules and scenarios have to be settled.

The sub-domains discovered through collaborative modeling are then classified as core, supporting, or generic (step 4 of `preferences-discovery-process`), which determines how much modeling rigor each one gets.

## What to insist on in the session

- Start from events, not from entities or tables, and keep solutions out.
- An event has a name that only the domain could give it: "Order Placed", not "Order Created", "Data Updated" or "Process Completed".
- Take the experts' words as they are, also where a programmer knows another one.
- Two experts who use different words for one thing, or one word for two, have shown a possible context boundary (`preferences-bounded-context-design`).
  Write both down instead of settling on one.
- Every doubt becomes a hotspot, and the session ends with reading them out.
- Write the kind of each note on the board's legend.
  Colours differ between methods: yellow is an aggregate in EventStorming and the story in Example Mapping, and a red note is a rule, a question or a hotspot depending on who drew it.

Ask experts in their own terms and draw the type yourself:

| Ask | It gives |
|---|---|
| Which kinds are there, and what do we know about each? | A sum type |
| Which stages does it go through, and can it skip one? | A state machine |
| What must change together, at the same moment? | An aggregate |
| When is this refused, and what do you call that? | The refusals |
| When this happens, what happens next without anyone asking? | A policy |

Alternatives, combinations, validation and lifecycles can be shown to experts as they are.
Functors, monads, effects and module signatures stay out of the conversation.

## From sticky notes to types

The results go into the project's Lean specification, before any code (`spec-anchored-architecture`).
Until the board has settled over more than one session, those types are provisional.

| Note | Becomes | Watch for |
|---|---|---|
| Event (orange) | A case of the event type, with the data written around the note as its fields | The order on the wall is one example, not a rule |
| Command (blue) | A case of the command type, answered by `decide : Command → State → Result (List Event) Refusal` | An accepted command that changes nothing returns an empty list; one that always produces an event may return a non-empty list |
| Business rule (red) | A constraint in a type, or a case in `decide` with its own refusal | A refusal is an error and not an event, unless the refusal itself is worth recording |
| Aggregate (yellow) | The state, `evolve : State → Event → State`, and a module that hides the state | It is as large as its invariant, and not as large as the noun on the note |
| Policy (purple) | A function from an event to a list of commands | Events can arrive twice, so a repeated one must not repeat the effect |
| Read model (green) | A function from events to what someone sees before deciding | It may be out of date, so `decide` checks an invariant against the aggregate's own state and never against a read model |
| External system (lilac) | An interface whose signature says that it is asynchronous and can fail | Its data enters through a translation layer (`preferences-bounded-context-design`) |
| Hotspot (pink) | A signature without a definition, and a question with someone to answer it | Do not fill the gap with a guess |

`preferences-domain-modeling`, Pattern 5, has the Decider that these parts form, and `preferences-event-sourcing` says how the events are stored.
A failure that did happen, such as "Payment Failed" after stock was reserved, is an event and usually needs a compensating one, "Inventory Released".

Read the finished types back to the experts in their own words, and correct the types where they object.

### From stories

- Each activity should match a command or a look at a read model; one that matches nothing shows a gap.
- An event that appears in no story is either a rare case that needs a story, or invented.
- A document that changes its name when it is handed on, such as proposal, contract, work order, marks a possible context boundary.

## From example cards to tests

The four cards are the story (yellow), its rules (blue), examples under each rule (green) and questions (red).
A rule with several red cards is not ready to be implemented, and a story with many blue ones is too large.
Ask for examples at and around each limit, where the rule does not apply, where two rules meet, and where something fails midway.

- **A green card becomes a scenario or a test with the values of the card** as literals.
  Compute no expected value with the formula of the implementation: a discount test that multiplies by 0.9 repeats the mistake it should find.
- **Several examples of one rule suggest a property**, which states a relation rather than the formula: the discounted price is never above the original, and discounts do not stack.
- **A red card becomes a skipped test whose reason states the question**, or a rule left open in the specification, so that nobody implements a guess unnoticed.

`atdd-outer-loop` routes each rule to a scenario, a property or a proof, and `bdd-gherkin-formulation` writes the scenarios.

## What to keep

- Photograph or export the board, and write down the reasons and the open questions on the day itself; the board alone does not carry them.
- Before anything leaves the room, take names, customer data and other confidential details off it, or keep it where only the participants can read it.
- Each hotspot becomes an issue.
- The specification holds the model from then on: what the implementation teaches is corrected there, and the board is kept only as a record.
- The words connect them: events, commands and types carry the same names on the board, in the specification and in the code.
  Commit messages and comments do not name the workshop.
