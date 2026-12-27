---
name: preferences-domain-modeling
description: Functional domain modeling with DDD principles, covering aggregates and the Decider, smart constructors, state machines, workflows, and the split between domain and infrastructure errors. Load when designing domain types, aggregates or business logic.
---

# Functional domain modeling

"Domain" means any subject that needs precise modeling: business rules, scientific data processing, computational models, infrastructure configuration.

The method is that of Scott Wlaschin and Debasish Ghosh.
Alternatives are sum types, so that a state that must not exist cannot be written.
A constructor checks what the type alone cannot say.
Commands and events are types of their own, and operations come with laws that a test can check.
Such a model is the vocabulary of a contract, and `refinement-driven-development`, `references/the-laws.md`, lists the laws that code and stored data keep towards it.

## Before the types

Domain types are written straight from the project's type-checked Lean specification (`spec-anchored-architecture`), so a change of the model starts there.
They model the domain in memory.
A table stores these types and does not define them.
Its columns have an authority of their own (`preferences-data-modeling`), and `refinement-driven-development`, "Stored data", says how the two are kept in agreement.

The model rests on discovery with people who know the domain; without it, types follow technical convenience.
`preferences-discovery-process` has the whole discovery workflow, including strategic domain analysis, whose Core/Supporting/Generic classification determines the type sophistication applied to each domain.
Within a domain, whether one promise deserves more than a checked constructor is decided for that promise, by what tests cannot reach.
`preferences-collaborative-modeling` says how the notes of a workshop become events, commands, aggregates and policies.

A bug fix, maintenance, or a small feature inside a known context needs no new discovery session.
Check first that the notes or the specification it rests on are still true: a stale model misleads more than none.

`preferences-python-development`, `preferences-typescript-nodejs-development` and `preferences-rust-development` say how these patterns look in each language.

## Universal patterns

### Pattern 1: Types as domain vocabulary

Types, functions and errors carry the words of the domain experts, not programmers' synonyms.
`preferences-algebraic-data-types` says which primitives get a type of their own.

### Pattern 2: Smart constructors for invariants

The constructor is private, and creation returns a `Result` with a typed error.

- **Every way in goes through the check.**
  Deserializing, copying with changed fields and assigning to a field can each make a value that the constructor would refuse.
  In Rust, a derived `Deserialize` on the checked type skips the constructor; `#[serde(try_from = "...")]` calls it.
  Use that attribute only on a checked type outside the domain layer; a domain type is made from the stored type with `TryFrom` (`preferences-rust-development`).
  In Pydantic, assignment on a model that is not frozen and `model_copy(update=...)` both skip the validators.
- **Every public operation keeps the invariant**, not only the constructor, so a property test runs over sequences of operations.

### Pattern 3: State machines for entity lifecycles

Each state is a type with only the data it has, and a transition is a function from one state to a `Result` of the next.
An operation that is allowed in one state only takes that state's type: a password reset accepts a `VerifiedEmail`.
Status flags beside optional fields are the form to replace.

### Pattern 4: Workflows as type-safe pipelines

A workflow is a function from a command to events or a typed error.
Its dependencies are parameters, placed before the input so that they can be bound first, and its signature shows that it can fail and that it is asynchronous.
Checks come before the first step that writes, charges or sends.
A later failure does not undo such a step; undo it with a compensating action, or let it start from the saved event (`preferences-event-sourcing`).

### Pattern 5: Aggregates as consistency boundaries

An aggregate is as large as the invariant that has to hold at every moment, and no larger.

- Its members are loaded and saved together, in one transaction, and change only through the root.
- It refers to other aggregates by id, never by embedding them.
- Things that are created separately, or need not agree at every moment, are separate aggregates; a rule across them holds only after a delay, and a policy or process manager restores it.

#### The Decider

The rules of an aggregate are two pure functions and a starting state:

```
decide  : Command → State → Result (List Event) Refusal
evolve  : State → Event → State
initial : State
```

- **An accepted command that changes nothing returns an empty list.**
  The state does not show that a command is a repeat: a late repeat of "set to A" would undo a later "set to B".
  The code that saves records the command's key in the same step as its events, and a command whose key is already recorded changes nothing (`preferences-distributed-systems`, "Repeated messages").
  A command that always produces an event when it succeeds may say so with a non-empty list.
- **A refused command is an error, not an event.**
  Nothing happened in the domain, so nothing is saved.
  Each reason is a case of its own in the refusal type, so that callers and tests can tell the reasons apart.
- **Record a refusal as an event only where the refusal itself is worth recording**, for example a declined payment on which other workflows act; `preferences-event-sourcing`, "Law 6", has the rule.
  `evolve` leaves the state unchanged for it.
- **`decide` performs no I/O**, so its error type holds domain refusals only.
  Database and network errors come from the code that loads and saves.
  The current time and new ids are passed in with the command.
- **`evolve` is total and cannot fail**, because its events have already happened.
- **State is optional where the aggregate may not exist yet**: it starts as `None`, and no separate "uninitialized" state is needed.
- **Events are saved only if the stream is still at the version the decision was made on**, read together with the events.
  Otherwise load again and decide again; saving anyway breaks the invariant that `decide` has just checked.

In Lean and in every language the same three parts keep these names, so that the specification and the code can be run on the same cases (`refinement-driven-development`).
`preferences-theoretical-foundations`, `references/decide-evolve-lens.md`, says how to find the two in existing code, what follows from their shape, and when two Deciders may be combined.

### Pattern 6: Repositories as generic modules

- A repository is an interface for one kind of aggregate, passed to the workflow as a parameter like any other dependency.
- It saves with the version that was loaded and fails when the stored version is another, as the Decider's store does; an unconditional save loses the other writer's change.
  The comparison is part of the write, `UPDATE … SET …, version = version + 1 WHERE id = $1 AND version = $2`, and no changed row means a conflict.
  Reading the version first and writing afterwards loses the change just the same.
- It offers the queries the domain needs by name.
  A `query_by(predicate)` that takes any function can only load everything and filter in memory.

### Pattern 7: Domain errors vs infrastructure errors

Ask: would a domain expert recognize this error?

- **Yes: a domain error.** A case in the error type of the operation, for example "calibration failed: quality below threshold" or "user not found".
- **No, but the program can meaningfully go on: an infrastructure error**, such as a timeout or a full disk, in a type of its own.
- **No, and it cannot: a defect**, such as a broken invariant or running out of memory.
  It panics or throws, is caught only at the outermost level, and is fixed rather than handled in the domain.

`preferences-railway-oriented-programming` says how each kind is returned, retried and recorded.

## Module algebra for domain services

A domain service has three parts, after Debasish Ghosh's "Functional and Reactive Domain Modeling":

- the algebra (an interface whose types stay abstract),
- one or more interpreters of it (its implementations, for example the database and an in-memory one), and
- the programs that are written against the algebra alone and run with one interpreter.

For an aggregate, the Decider's type is the algebra, one Decider an interpreter of it, and the code that loads, decides and saves a program written against it.

- The algebra states laws beside its types, and one test suite checks them against every interpreter, or a test that passes in memory says nothing about the database.
- The algebra is a capability interface, not a stack of monad transformers; `preferences-theoretical-foundations`, `references/effects-handlers.md`, says why.
- `preferences-architectural-patterns` says in which layer each part stands.

## Sources

Scott Wlaschin, "Domain Modeling Made Functional"; Debasish Ghosh, "Functional and Reactive Domain Modeling".
