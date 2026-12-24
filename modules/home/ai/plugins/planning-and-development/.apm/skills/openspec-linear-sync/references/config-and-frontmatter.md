# Registry, binding and ledger

The binding of a change to its issue stands in one place, the frontmatter of its `proposal.md`.
It refers by key to `openspec/linear.yaml`, which holds only what all changes of the repository share.

## Frontmatter of `proposal.md`

```yaml
---
linear_story_id:
linear_story_identifier:
linear_story_title:
linear_story_url:
linear_story_state:
linear_team:            # required; a key under teams in openspec/linear.yaml
linear_project:         # optional; a key under projects; leave the line out when the issue has no project
# sync ledger: what was last written to Linear
last_synced_state:      # a state name of linear_team
last_synced_at:
review_round: 0
max_review_rounds:      # optional; overrides defaults.max_review_rounds
attempt_log:
  - { at: "<iso-8601>", transition: "<from>-><to>", outcome: "dropped|failed|posted", note: "<short>" }
---
```

Write the binding and the ledger at the step from Backlog to Todo, before anything reads them: apply does.
If the chosen team or project is not in the registry yet, add it there at the same step.

An issue without a project is a full case and no gap: leave `linear_project` out, and add no placeholder to the registry.
Tell the person at the bind that the archive will then mirror none of the change's specs, and offer to bind a project.
When it gets a project later, set `linear_project`, add the project, and the next archive writes its documents.

Beside `proposal.md` stands `linear-description.md`, the description exactly as Linear returned it after the last sync.
Commit it with the change, so that a sync from another checkout can compare too.

## `openspec/linear.yaml`

```yaml
workspace:
  slug: "<workspace-slug>"          # goes into every --workspace and into the gate
  id: "<optional-workspace-id>"
defaults:
  archive_documents:
    enabled: true
    title_prefix: "OpenSpec:"
    unmirrored: ["<capability-name>"]  # never mirrored: the spec exceeds Linear's document size limit
  max_review_rounds: 3
  issue_label_filter:
    name: "<optional-default-label>"   # narrows Backlog candidates only
teams:
  "<TEAM-KEY>":
    id: "<linear-team-id>"
    name: "<team-name>"
projects:
  "<project-slug>":
    id: "<linear-project-id>"
    name: "<project-name>"
    teams: ["<TEAM-KEY>"]          # a Linear project can belong to several teams
    archive_documents:             # one entry per capability, written at the archive
      "<capability-name>":
        id: "<linear-document-id-or-slug>"
        url: "<linear-document-url>"
        title: "OpenSpec: <capability-name>"
```

- Never rename a team key or project slug, since changes refer to them. A renamed project keeps its slug; the `id` still finds it.
- Never put a binding, a ledger or a document entry outside its project here: several changes run at once and would overwrite one another.
- The registry assumes one `openspec/` root per repository, and has no initiatives, cycles, milestones, sub-issues or assignees.
- A capability in `unmirrored` has its only current copy in the repository. Documents already listed for it stay as they are and are no longer updated.

## AFK and Manual have no `proposal.md`

In AFK the binding stands in the metadata of the plan file, and so do the round counter and the attempt log where that mode keeps them; this is not wired up from end to end yet.

In Manual mode the binding lives in a beads issue field, with the team and project if they are needed; the registry still resolves their ids.
There is no `review_round` and no `attempt_log`: the human is the regulator, and lifecycle status is managed directly via the beads issues, which are the authoritative task ledger in Manual mode, and Linear.

Where beads is used, in Manual mode or as a drill-down, a map from a beads id to the OpenSpec change id or the plan's path may be kept.
It is a reference and never a second ledger.
