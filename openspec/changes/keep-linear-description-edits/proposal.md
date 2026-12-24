## Why

The requirement on the Linear issue description tells the overlay to write
its text whenever it differs from what Linear holds. A person who corrects
the description in Linear loses those words at the next sync, and the first
sync replaces the story that the person wrote when they opened the issue.
The overlay neither notices nor reports it.

## What Changes

- `openspec-linear-sync`: "Mirror the Linear issue description from
  proposal.md business content" keeps the source and content of the
  description, and loses the sentence that human edits are never
  reconciled.
- New requirement "No description write replaces a person's words": before
  each write, the first included, the overlay compares the present
  description with the text the last sync left, and does not write when
  they differ. It states the small window between reading and writing that
  remains, because linear-cli offers no conditional update.
- New requirement "A person decides about their edit of the description":
  the edit goes into proposal.md or may be replaced, on the person's word.
- New requirement "The change keeps the description the last sync left":
  the text is in `linear-description.md` in the change directory.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `openspec-linear-sync` (stratum: `interface`): when the overlay may write
  an issue description. Its trust boundary is the description as Linear
  returns it on reading: an edit made between that reading and the write is
  not seen.

## Impact

- Specs: `openspec/specs/openspec-linear-sync/spec.md` at archive.
- Skills: `openspec-linear-sync`, in its `lifecycle.md`,
  `config-and-frontmatter.md` and `linear-cli-mapping.md`.
- Changes already bound to an issue have no `linear-description.md`, so
  their next description sync stops once and asks.
- The project documents written at archive stay mirrors that are replaced
  in full.
- Code and hosts: none.
