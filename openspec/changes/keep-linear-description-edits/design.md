## Context

The overlay writes an issue description from proposal.md at the bind and
again after later edits of the proposal. An agent that uses a person's key
appears in Linear's history as that person, so the history cannot tell
whose edit a description carries. The overlay needs its own record.

The change alters no part of the repository's module structure, so no map
is concerned. It does depend on the order of a read and a write that others
can come between; D4 states what remains open there.

## Goals / Non-Goals

**Goals:** no description sync silently replaces words a person wrote.

**Non-Goals:** merging the two texts automatically; the project documents
written at archive.

## Decisions

### D1: Keep the text, as Linear returned it, in a file of the change
- **Choice**: `linear-description.md` beside proposal.md, committed with the change, holding the description read back after the write.
- **Rationale**: Linear may store Markdown in another form than it received, so a comparison with the text that was sent could report an edit nobody made. A committed file lets another checkout compare too.
- **Alternatives considered**: a hash in the frontmatter (rejected: it shows that something changed, not what); Linear's history (rejected: see Context).

### D2: The person decides
- **Choice**: on a difference the overlay writes nothing and asks. An edit enters proposal.md only on the person's word.
- **Rationale**: proposal.md stays the source of the description, and an edit in Linear may change the scope, which is not the overlay's to accept.
- **Alternatives considered**: taking each edit into proposal.md automatically (rejected for that reason).

### D3: The first write follows the same rule
- **Choice**: with no `linear-description.md`, only an empty description is written over.
- **Rationale**: the issue usually exists before the change and holds the person's own story.

### D4: A small window is accepted
- **Choice**: the read and the write stand next to each other, and the text read back is compared with the text sent before it is stored.
- **Rationale**: neither `linear issue update` nor Linear's `issueUpdate` mutation takes an expected version. An edit made between the two calls is overwritten; one made after the write shows in the text read back.

## Risks / Trade-offs

- [Risk] Linear returns an unchanged description in a different form later, and a sync stops without an edit. → Mitigation: it asks and loses nothing. How a real workspace returns the text has not been observed; the recipe ran against a stand-in.
- [Trade-off] A sync that no person attends waits for an answer. → Accepted: local work continues, and the skip is in the attempt log.
