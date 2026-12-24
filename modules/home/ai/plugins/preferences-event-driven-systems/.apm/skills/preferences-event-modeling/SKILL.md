---
name: preferences-event-modeling
description: Event Modeling methodology with 7-step process, and the event model as a Lean specification. Load when designing event-driven systems or creating event models.
---

# Event Modeling

Event Modeling, Adam Dymitruk's method, describes a system as a line of events in time, with the command behind each event, what its actor sees before giving the command, and the scenarios that must hold.
The result is written into the project's type-checked Lean specification, and code is written from it afterwards.

It does not need an EventStorming session before it.
Use EventStorming (`preferences-collaborative-modeling`) first when people disagree about the domain or its words, and Event Modeling when the fields, rules and scenarios have to be settled.
`preferences-discovery-process` says where both stand in the whole process.

## Before the first step

Ask for the workflow to be modeled, the people and processes that act in it, the outside systems it touches, and what can go wrong.
Settle whether one bounded context or a flow across several is meant.

### From an existing system

An existing system already has a model, and its code shows it.
Each write to stored state, and each row of an audit or history table, points to an event; name it in the past tense for what happened in the domain, not for the table.
Each handler that causes such a write, whether an endpoint, a form submission, a queue consumer or a scheduled job, points to a command, and its validation gives the refusals.
Each query that informs a decision or a screen, and each cached or denormalized copy, points to a read model.
Tests, validation messages and the handling of edge cases give the Given-When-Then scenarios.
The code shows what the system does, not what it should do, so ask domain experts about each rule found this way before it enters the specification, and list what the model needs and the code does not have.

### From an EventStorming board

| On the board | In the event model |
|---|---|
| Event, command, read model | The same, with its fields added |
| Policy started by a schedule or a query | Automation |
| Policy started by an outside event | Translation |
| Aggregate | Aggregate, assigned to a bounded context in step 6 |
| Hotspot | A scenario that settles the question, or an open rule |
| Outside system | An external event |

## The seven steps

Take steps 3 to 5 together for one event, then for the next.

### 1. Brainstorming

What happens in this workflow, from its trigger to its end, including when it fails?
Write each event in the past tense.
Events proposed by a language model are a draft: domain experts say what is missing and what never happens.

### 2. The plot

Read from left to right, do the events tell how the work goes?
Who acts at each event?

There is one lane for each actor, and lanes are for actors only.
An actor is a person's role, or Automation for timers and background jobs.
A lane named after a system is a mistake to correct: where our system starts the action, the lane is Automation, and where a person starts it, the lane is theirs.
A device or service that acts on its own gets no lane; what it sends is an external event.
Which system owns what is decided in step 6.

The order on the line is one example of how events follow each other, and does not say that one causes the next.

### 3. The storyboard

What does the form look like when this actor does this?
Its fields, in the order the actor thinks of them, are the fields of the command.
For Automation, ask what a robot would have to fill in: an automated event has a command with fields too.

For the event, ask which facts are worth recording.

### 4. Inputs

What does the actor call this action?
Name the command in the imperative, from the actor's side and in the domain's words: "Request Payment", not "Process Payment Request".
Which rules decide whether it succeeds, and what is each refusal called?

### 5. Outputs

What does the actor need to see before deciding to give this command?
That is the read model of the step: it stands before the command it informs, although it is computed from earlier events.
Every field in it must come from an event; a field that no event supplies shows a missing event or a missing field.

An event may have several read models and has exactly one command, except an external event, which has none.

### 6. Conway's law

Which aggregates would one team own?
Assign each aggregate to a bounded context by that answer, and not by the lanes: a lane says who acts, and a context says who owns the rules.

### 7. Scenarios

Given which state, when what happens, then which events or which refusal?
Write scenarios for the rules that let a command succeed or refuse it, for the condition of each translation, and for what makes an item eligible for each automation.

To plan releases, assign scenarios to them and read the line for one release alone.
Each event in it must be reachable from the start with what that release contains, even where the missing event has no scenario of its own.

## Events that no person causes

**External event.**
Something outside the system happened, such as a device sending its position.
Keep the event and the type of its data; give it no command and no read model, because neither is ours.

**Translation.**
An external event arrives, and a rule decides whether it means something in the domain: a position far enough from the hotel means that the guest has left.
Its read model is the incoming data, not a query, and its command is the domain action.
It handles one arrival at a time and may end in nothing, so its scenarios cover both outcomes.

**Automation.**
A process looks for eligible items and gives one command for each: every booking whose check-out date has passed and whose guest has left.
Its read model is the query, with the fields it filters by marked as such.
A run that is repeated must not process an item twice, so the event of the first run has to make the item ineligible.
Where it calls an outside service, the domain event is recorded only after the call has succeeded, by a second command that carries the result.
A run that stops between the two calls the service again, so the call carries an idempotency key derived from the item.

## The model in the Lean specification

`spec-anchored-architecture` says how such a specification is kept; this section says what an event model puts into it.

| In the event model | In the specification |
|---|---|
| Actors, automation included | A type of actors, and a function that says which actor may give a command |
| Commands and events with their fields | One inductive type for each of the two |
| Reasons why a command is refused | An inductive type of refusals |
| Rules of an aggregate | `decide`, which answers a command with events or a refusal |
| Read models | Functions from the events to what the actor sees |
| Translation of an external event | A type for the incoming data, and a function from it to a command or to nothing |
| Automation | A function from a read model to the commands to give |
| A workflow in time | A named list of steps, each saying who gives which command, which Lean runs |
| Given-When-Then scenarios | Examples that Lean checks |
| Bounded contexts | A namespace or module each |
| Hotspots and open rules | A signature in a structure, without a definition |

A workflow that uses a renamed command no longer compiles, and a scenario that a changed rule contradicts fails.
[references/model-in-lean.md](references/model-in-lean.md) is a small model to start from; it leaves out translation, automation that reads a read model, and open rules.

Whatever was used to find the model, sticky notes or a diagram, does not hold it.
Later changes are made in the specification first.

In the code, each aggregate becomes a Decider (`preferences-domain-modeling`), and its events are stored and replayed as `preferences-event-sourcing` says.
`refinement-driven-development` says how to run the specification and the code on the same scenarios.

## Pictures

A diagram is drawn from a workflow in the specification, with one lane for each actor and time running from left to right; it is never the model itself.
Bounded contexts get a diagram of their own, with the aggregates grouped by context.
`preferences-architecture-diagramming` says which format to use.

| Element | Color |
|---|---|
| Command | blue `#3498db` |
| Event | orange `#e67e22` |
| Read model | green `#2ecc71` |
| Aggregate | yellow `#f1c40f` |
| External system | purple `#9b59b6` |
| Hotspot | red `#e74c3c` |

## Source

Adam Dymitruk, [Event Modeling: What is it?](https://eventmodeling.org/posts/what-is-event-modeling/)
