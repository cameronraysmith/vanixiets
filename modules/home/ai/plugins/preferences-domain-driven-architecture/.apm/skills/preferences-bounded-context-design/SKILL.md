---
name: preferences-bounded-context-design
description: Bounded context design, covering where to draw a boundary, which relationship to choose between two contexts, translation layers, data contracts, and how the Bounded Context Canvas becomes modules. Load when designing service or module boundaries or integrating two systems.
---

# Bounded context design

`preferences-discovery-process` finds the contexts, in its steps 3 to 6; this skill settles their boundaries and relationships.
The model inside a context belongs to `preferences-domain-modeling`.

## Where a boundary goes

Draw one where the same word means different things, where the same thing obeys different rules (an order that may still change, and one that is being shipped), or where different people own the rules.
A sub-domain is found and a context is designed, so one sub-domain may have several contexts.

A context is a boundary of the model, not of deployment.
In one program it is a module with a public interface, and calls through that interface are enough; a separate service or a message broker needs a reason of its own.
Whatever the deployment, **no context reads or writes another context's tables.**
They may lie in one database, each owned by one context.

In the project's Lean specification each context is a namespace or module, and its imports say which context may depend on which (`spec-anchored-architecture`).

## Which relationship to choose

| Situation | Relationship |
|---|---|
| The other model fits and changes rarely | Conformist: use its types as they are |
| The other model does not fit, or changes often | Anti-corruption layer |
| Several consumers need the same thing | Open host service with a published language |
| Both sides must change together, and their people already work together | Partnership, for as long as that lasts |
| A small, stable concept is the same on both sides, such as money | Shared kernel, changed only with the agreement of every user |
| Connecting them costs more than duplication | Separate ways, written down as a decision |

Start with separate types and share them only once they have proved to be the same; two concepts that merely look alike pull a shared kernel apart.
Several conformists behind one volatile upstream, or a cycle between contexts, are reasons to look at the boundaries again.

## Translation layers

An anti-corruption layer is a set of functions from the other system's types to a `Result` of ours.

- It validates, and builds our types through their constructors, so that invalid data stops at the boundary.
- It answers a value it does not know, such as a new status code, with an error, never with a default.
- It works inward only: the other system sees nothing of our model.
- It is the only place that imports the other system's types.

Read as mathematics, the layer is a functor between the two models: it maps types and operations, and keeps their composition and relations.
Because it may refuse a value, it is a functor into computations that can fail, not into our plain types.
The use of this reading is a test: an order still belongs to the same customer after translation, and translating the result of an operation gives the same as performing it on the translated input.
The second part is the law in `refinement-driven-development`, "Stored data", check 3, with the other system's value in place of the stored one.

## Data contracts

A published language is a schema that belongs to the boundary and not to either side; each side translates between it and its own model.

- Write a data contract for the output of a context once it has two kinds of consumer, or one consumer in another context.
- Check that the contract is valid and agrees with the tables behind it.
- ODCS and ODPS are formats for publishing the contracts of a context's data and data products.
  LinkML can hold the schema and generate Pydantic, SQL DDL, JSON Schema, protobuf and TypeScript from it.
- The table behind a contract keeps its one Arrow authority; `preferences-data-modeling` says how that schema may come about.
- A published contract has a version.
  Before a field is removed, renamed or given another meaning, find its consumers and move them to the new version; removing the old one comes last.
  Inside a context, where every user of a type changes with it, no compatibility is kept (`preferences-change-management`).

## From canvas to modules

The [Bounded Context Canvas](https://github.com/ddd-crew/bounded-context-canvas) is a worksheet for one context.
What it settles moves to the place that holds it, and the sheet is not maintained beside it:

| Section of the canvas (version 5) | Where it goes |
|---|---|
| Name | The module's name, in the specification and the code |
| Purpose | The module's documentation; a feature that does not fit it belongs elsewhere |
| Strategic classification | Step 4 of `preferences-discovery-process` |
| Domain roles | The kind of interface: mostly queries, or commands with transactions |
| Inbound communication | The public functions, commands and events, and a data contract where one is due |
| Outbound communication | The imports, behind a translation layer where the model does not fit |
| Ubiquitous language | The names of the exported types, and the glossary (`ubiquitous-language`) |
| Business decisions | `decide` and the invariants of the types |
| Assumptions | The assumptions about the world (`preferences-requirements-engineering`) |
| Verification metrics | Measurements that show whether the boundary is a good one |
| Open questions | Signatures without a definition in the specification |

## Context maps

A context map labels each arrow with its relationship and with the mechanism, such as a call, a queue or a file.
It is a picture of the dependencies in the specification, so change those first.
`preferences-architecture-diagramming` has the choice of format.

One team owns a context, so that it can change the model without another team's agreement.
Where the teams cannot change, record the boundary that was bent to fit them.

## Neighbours

`preferences-event-sourcing` has integration by events and process managers, and `preferences-distributed-systems` what changes when contexts run apart.
