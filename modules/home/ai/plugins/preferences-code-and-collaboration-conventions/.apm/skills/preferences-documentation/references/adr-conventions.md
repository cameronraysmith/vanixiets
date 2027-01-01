# ADR authoring conventions

For architecture decision records in `docs/decisions/`, or in `docs/development/architecture/adrs/` in a project with requirements documentation.
The structure follows Richards and Ford, *Fundamentals of Software Architecture*, chapter 21.

## What constitutes an architecturally significant decision

In infrastructure as code: deployment topology, how modules are composed, how secrets are managed, network configuration, choice of platform.
Not: adding a package, a routine setting, a detail within an established pattern.
If you cannot give both a technical and a business reason, the decision may not need a record, or the proposed standard may not need to exist.

## Section structure

Seven sections, always in this order, so that records can be compared.

1. *Title*: `ADR-NNNN: Descriptive phrase`, which leaves no doubt what is decided, for example `ADR-0042: Asynchronous messaging between order and payment services`. A first-level heading or a frontmatter `title:`, as `SKILL.md` §"Markdown formatting conventions" says.
2. *Status*: Proposed, Accepted or Superseded, with the date. Optional list fields beside it: `- **Scope**: Data storage`, and `Related` with links to the records it builds on or affects.
3. *Context*: the situation that forces a decision, the area it concerns, and the alternatives considered, enough for a reader who meets the question for the first time.
4. *Decision*: what is decided, and why. The why matters more than how it is implemented. Give the technical and the business reason; the business reason is usually cost, time to market, user satisfaction or strategic position. If there is none, reconsider the decision.
5. *Consequences*: subsections Positive, Negative and Neutral, so that it becomes visible whether the benefits outweigh the costs.
6. *Compliance*: how it is checked that the decision is kept, by review or automatically. In a Nix repository that is `nix flake check`, a module assertion, a CI check or a property-based test.
7. *Notes*: original author, approval date, approved by, superseded date, last modified date, modified by, what the last modification was.

## Commanding voice

The Decision section commands: "We will use asynchronous messaging between services", not "I think asynchronous messaging would be the best choice".
The Context section describes.

## File naming and storage

- A four-digit number with leading zeros and a kebab-case name: `0042-asynchronous-messaging.md`.
- `index.md` in the same directory lists the records by category.
- A decision that spans repositories is stored in the one that holds the main implementation, and the others refer to it.

## Status lifecycle

- *RFC*, optional, before a proposal that needs structured feedback: set a deadline, then evaluate the comments, adjust, and move on to Proposed or Accepted.
- *Proposed*: awaits approval by a person, in the repository's review process where it has one; an agent never marks a record accepted on its own. It is changed in place, never superseded.
- *Accepted*: approved and ready to implement. Only an accepted record can be superseded.
- *Superseded*: update both records, the old one to "Superseded by ADR-NNNN" and the new one to "Accepted, supersedes ADR-NNNN". The link in both directions keeps rejected alternatives from being argued again.
- *Removed*: delete a record once no text cites it and nobody could still undo its decision by mistake. Git history keeps it. If a newer record supersedes it, first copy the rejected alternatives that still matter into that one.

## Antipatterns

- *A decision put off for fear of being wrong.* Decide at the last responsible moment, when waiting costs more than deciding with incomplete information. When you present options, say whether that point is reached: if so, recommend one; if not, say what information is missing and how to get it.
- *A decision discussed again and again*, because nobody knows why it was made. The missing part is usually the business reason.
- *A decision spread by mail or chat.* Copies diverge. Point to the record's path instead of repeating its content, and notify only those directly affected.

## Reconciling existing ADR collections

A repository can hold formal records and simpler ones among the working notes.
These conventions are for the formal ones.
Records in `docs/notes/` follow the lifecycle in `SKILL.md` §"Working notes": they are moved into the formal structure or deleted.

## Relationship to architecture diagrams

A record of a decision that affects topology, deployment or the relations between components links the diagrams that show it, and those diagrams name the record.
Diagram conventions are in `preferences-architecture-diagramming`.
