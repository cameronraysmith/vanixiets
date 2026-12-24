---
name: openspec-linear-sync
description: "linear-cli-driven Linear-to-OpenSpec lifecycle sync overlay that binds one Linear story per OpenSpec change, supports concurrent changes across multiple Linear teams and projects in one monorepo via the openspec/linear.yaml registry, mirrors lifecycle phase to Linear state, and runs the archive-time document upsert. Load when binding a Linear story to an OpenSpec change, mirroring lifecycle phase to Linear state, or running the archive-time document upsert."
---

# OpenSpec-Linear sync overlay

This overlay binds one Linear issue to one OpenSpec change and keeps the issue's state in step with the change.
It adds to the `openspec-*` skills and replaces none of them: they write the artifacts, do the tasks and archive.
Linear owns the business "what" and the state of the work, the repository owns the "how" and the steps, and `openspec/specs/` is the only source of the requirements.

Many changes can run at once, bound to issues of different teams and projects.
`openspec/linear.yaml` is the registry of the workspace, teams and projects; each change's binding and sync ledger stand in the frontmatter of its own `proposal.md`.

## The workspace gate comes first

Pass the gate in `linear-project-management` `references/linear-workspace-safety-gate.md` before any Linear call.

- `linear auth whoami --workspace <slug>` must report the workspace the person means, personal or work. Go by what it reports, not by `LINEAR_WORKSPACE`.
- Every command, reads included, carries `--workspace <slug>`, with the slug from `workspace.slug` in `openspec/linear.yaml`. Without it another workspace can be read or written.
- Never run a `linear auth` command that changes credentials.

If the workspace cannot be confirmed, or `linear` is not on PATH, change nothing in Linear, note it in the attempt log, and go on with the local work.
If `openspec/linear.yaml` is missing and no setup is under way, the overlay does nothing.

## Only linear-cli

Every operation goes through the `linear` command, never through a Linear MCP server.
The bundled `linear-cli` skill sends you to `linear skill show`, the guide the installed version prints; that and `linear <command> --help` decide every flag.

## A person chooses, nothing is inferred

- Setup asks one question, which selects team and project and offers "no label" as an answer. Never take a team, project or label from names, order or an obvious match.
- Never select a Backlog candidate yourself, not even the only one.
- The team is required. A project is optional and is never made up: a change without one runs through all states and only its spec mirror is left out.

## What goes to Linear

- **State**, at the four transitions and on the way back, each with one short comment.
- **Description**, from the business content of `proposal.md`, and never over words that a person wrote.
- **Specs**, only at the archive, as one project document per capability. Each document is a mirror that every archive replaces in full.
- **Never** `design.md`, `tasks.md` or their content.

After setup no Linear write blocks local work.
One that fails or is skipped goes into the attempt log and into the session's report, and is repeated at the next opportunity.

## The transitions

| Transition | Fires when | Also |
|---|---|---|
| Backlog to Todo | `proposal.md` is created | write the binding, seed the description |
| Todo to In Progress | the first `- [x]` stands in `tasks.md` | |
| In Progress to In Review | `verify.md` is created | |
| In Review to Done | `openspec archive` has succeeded | mirror the specs first |
| In Review to In Progress | `verify.md` is marked FAIL, or a person rejects | count the round |

Nothing else moves an issue to Done: `status`, `validate`, `sync` and `edit` never do, and neither does a merged pull request.
Read [references/lifecycle.md](references/lifecycle.md) before you write a state: when a person has moved the issue, nothing is written.

## References

| File | Read it when |
|---|---|
| [references/lifecycle.md](references/lifecycle.md) | a state, comment or description is about to be written, Linear and the files disagree, or a unit comes back |
| [references/config-and-frontmatter.md](references/config-and-frontmatter.md) | setting up `openspec/linear.yaml`, binding a change, or working without `proposal.md` (AFK, Manual) |
| [references/linear-cli-mapping.md](references/linear-cli-mapping.md) | you need the command: verbs, description recipe, archive mirror |
