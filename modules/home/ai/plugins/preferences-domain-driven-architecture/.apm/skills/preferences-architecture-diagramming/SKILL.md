---
name: preferences-architecture-diagramming
description: >
  Architecture diagramming framework based on C4 zoom hierarchy with
  Richards/Ford visual conventions, Wlaschin bounded context mapping,
  and Dilger event modeling patterns. Covers format selection (a model-based
  tool such as LikeC4 for architecture, D2, Mermaid, TikZ, PlantUML), diagram
  compendium specification, and integration with text-to-visual-iteration and
  scientific-visualization skills.
  Load when creating architecture diagrams, selecting diagramming tools,
  applying C4 levels to system documentation, or deciding which diagrams
  a project needs.
---

# Architecture diagramming

Which tool draws which picture, which diagrams a project needs, and what an architecture diagram must show.
How to compile a picture and check it by looking is in `text-to-visual-iteration`; color ramps, contrast and the other limits of perception are in `scientific-visualization`.

## Which tool draws it

This table decides for every kind of picture, not only for architecture.

| Picture | Tool |
|---|---|
| Architecture that is meant to be kept: C4 levels, context maps, deployment, interactions between modeled elements | A view of one typed model, today in LikeC4 |
| Designed or mathematical figure, plate diagram of a probabilistic model, figure for a paper | Typst, with CeTZ for shapes and Fletcher for nodes and arrows |
| Quick diagram, small flow inside Markdown, throwaway sketch of anything | Mermaid |
| Picture of an event model | Mermaid, or Typst where it should look finished; the model itself is in the specification (`preferences-event-modeling`) |
| Module, workflow or data flow whose elements are not in the architecture model | Mermaid, or Typst for a designed figure or notation of type theory |
| Large graph that must lay itself out, such as dependencies or calls | Graphviz |
| Protocol sequence with creation, destruction and several kinds of message | PlantUML |
| A picture that already exists in D2, TikZ or PlantUML, or belongs to an existing PlantUML pipeline | The tool it is in |
| A new picture other than architecture, in a project that already uses D2 or TikZ | That tool is allowed beside the one named above; new architecture still goes into the model |

- A sketch of architecture worth keeping is entered into the model, not polished.
- Any other quick diagram that later needs exact positions, a finished look or mathematics is redrawn in Typst.
- For a tool not in this table, ask the same questions: what is drawn, who reads it where, and which programs are at hand.

## One model with many views for architecture

Each element and relationship is declared once, and each view selects what it shows, so a renamed element changes in every view, where separate files drift apart unnoticed.
Use a model from the first architecture diagram the project means to keep, however small: the second one is then a view and not a second description of the system.
[LikeC4](https://likec4.dev) is today's example; the rule rests on these properties and not on the product.

- Declare the kinds of elements and relationships with their shape and style in the model; this is the project's library of shapes.
- LikeC4 draws every relationship dashed by default, so set `line solid` for synchronous and `line dotted` for asynchronous kinds:

  ```likec4
  specification {
    element service { style { shape rectangle } }
    element store { style { shape cylinder } }
    relationship sync { line solid }
    relationship async { line dotted }
  }
  ```

- Element views serve the C4 levels and context maps, deployment views the topology, and dynamic views an ordered interaction.
- Validate the whole model before rendering, and let CI fail on warnings: `likec4 validate --max-warnings 0`.
- What is generated from the model, including D2 or Mermaid sources, is build output: change the model, never the copy.

## Which diagrams a project needs

This is a menu and not a list to complete; a diagram of something obvious is only maintenance.

| Diagram | C4 level | Draw it when | Leave it out when |
|---|---|---|---|
| System context: users, the system, what lies outside | 1 | A project starts, or people must be oriented | The boundary is obvious and stable |
| Container: what is deployed on its own, and how it communicates | 2 | Topology affects decisions, or several teams own parts | There is one container |
| Component: main parts of one container | 3 | Developers need a map | The code shows it |
| Module: types, functions, options and their conditions | 4 | Types or conditional options depend on one another in complex ways | The interface explains itself |
| Deployment: machines, networks, and what runs where | 1 to 2 | More than one machine or more than one container | One machine, one container |
| Context map | 2 to 3 | Several contexts communicate | One context |
| Workflow: command in, events out, with the gates | 3 | It branches, or the data must be shown to be complete | A sentence says it |
| Interaction in time | 2 to 3 | The order of messages matters | A label on an edge says it |
| Data flow: sources, transformations, stores | 2 to 4 | Data pipelines, distribution of secrets, configuration values | It follows the structure already drawn |

Where to begin:

- **New application:** context and container; components and context map as the model grows, and an event model where the system runs on events.
- **Existing system to be migrated:** the container view as it is and one of the target, from the same model.
  Add a deployment view when the infrastructure changes, and a decision record for each migration decision.
- **Infrastructure as code:** deployment, then containers, then modules, and a data flow for secrets and configuration values.
- **Library or tool of one component:** a module diagram, or none.

The fourth level is called "module" here and not "class", because the code is functions, types and Nix modules.

## What an architecture diagram must show

- **Its place in the whole.**
  Show the containing diagram with the part marked before you show the part.
- **A title, and a label on every element and every line.**
  Only what the whole audience knows may go without one, and never one of two lines that join the same pair.
  A label says what the thing does ("order processing"), not its technology; technology has a view of its own.
  On a data flow, each arrow points the way the data goes and names the data and any transformation.
- **A key** for every shape, arrowhead or color that does not explain itself.
- **Line style:** solid is synchronous, dotted is asynchronous.
- **Shapes:** a cylinder for stored data, a rectangle for a service or component, a 3-D box for a deployable artifact, and in a component view a shape of its own for an external interface; the same everywhere in the project.
- **Status with a second cue on the element itself**, such as a tag, a border or an icon, for planned, deprecated, failing or undecided things.
  Color alone never carries a meaning, and a legend does not count as the second cue.
- **One concern for each view.**
  Topology without product names is the base; technology, trust boundaries, transactions or personal data are further views of the same model.
- **Color groups by the purpose of the view**, such as context, zone or trust level.
  The palette of event models belongs to event models only (`preferences-event-modeling`), and measured values such as latency use the ramps of `scientific-visualization`.

Begin rough: a few elements and one view, or a Mermaid sketch, and polish only what has been agreed.
People defend a drawing in proportion to the time spent on it, so judge the content apart from the finish.

## Bounded contexts

- Show a context at the level at which it is deployed today: a component inside a monolith, a container where it runs on its own.
  Mark contexts that may be split off later.
  Draw them decoupled from the start all the same, and begin with one deployable unit, because a clean edge can be deployed apart later and a wrong split is hard to undo.
- **The edge of a context is a trust boundary with two gates, each drawn as an element of its own.**
  The input gate validates and translates outside data into the domain's terms.
  The output gate turns domain objects into the data that is sent and drops what must stay inside.
  Label each with what it checks, translates or removes.
- A workflow lies inside one context.
  One that is called from outside reaches a little over the edge; a private one is fully inside.
  A process over several contexts is a chain: event, queue, translation into a command at the next context's edge, next workflow.
  Draw the queue as an element, name the event before it and the command after it, and use dotted lines.
  Give each consumer an event with what it needs, and not one event with everything, which ties all consumers to one schema.
- In a workflow drawn from left to right, input and output stand at the ends and pure domain logic in the middle.
- **On a context map every connection names its relationship.**
  The arrow points from the side that sets the contract to the side that follows it.

| Relationship | How it is drawn |
|---|---|
| Shared kernel | A line with two heads, or an overlap of both contexts |
| Customer/supplier: the downstream context sets the contract | An arrow from downstream to upstream |
| Conformist: the upstream context sets it | An arrow from upstream to downstream |
| Anti-corruption layer | An element of its own between the two, labeled with what it translates |

`preferences-bounded-context-design` says which relationship to choose; customer/supplier fits where the downstream context can set the contract and the upstream provides what it asks for.

To check a data flow or an event model for gaps, trace every attribute of a read model to an event, and every attribute of an event to a command or a named outside source.
An attribute without a source is a gap in the design.

## Infrastructure

- The levels are the fleet with its networks, outside services and operators; what is provisioned and monitored on its own; the parts of one such unit; and the modules of its configuration.
- An event model of operations works the same way: command lines, dashboards and alerts are the screens, "secret rotated" or "machine provisioned" are events, and timers and pipelines are actors beside people.
- **What crosses a trust boundary is a translation, even when it runs by itself; what stays inside is an automation.**
  A push that arrives at the build service is a translation, its decision to deploy an automation, and the deployment to another machine a translation again.
  Draw gates at each translation.
- For Nix modules draw which options a module declares, which modules it imports, which options it reads from others, and which conditions (`mkIf`) read `config`.
  A loop between modules is only a hint; an option whose value depends on itself through such conditions is an infinite recursion.
- An infrastructure decision that would be costly to reverse because machines, imports or provisioning would have to change gets a decision record, whether or not a diagram shows it (`preferences-documentation`, `references/adr-conventions.md`).
