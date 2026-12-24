# jj mode: switching, agents, handing over

How to work in a jj checkout is in `jj-version-control`: `SKILL.md` for the join, routing and shared checkouts, `diamond-workflow.md` for an epic with several chains, `tiered-ceremony.md` for how much of it the work needs.
This page has only what lies around it.

## Switching modes

Only when the person asks for it.

- To jj: `jj git init --colocate`, then work as in `jj-version-control`. Uncommitted edits become the working-copy commit. git's `HEAD` detaches with the first `jj new`; that is normal and is never repaired.
- Back to git, only in a repository nobody else uses, with `@` empty and without a join (there `@-` is the join): `git checkout <name>` for the chain's bookmark. `.jj/` can stay.
  If the bookmark is behind its chain, set it first, `jj bookmark set <name> -r @-`, but only when `jj log -r '<name> ~ ::@-'` shows nothing; otherwise it would move sideways or backwards, which jj only warns about.

## Names

A bookmark stands for an epic or an independent piece of work, named as in `SKILL.md` §"Branch workflow"; the commits in its chain are the issues.

## Agents

Agents edit the shared working copy; the dispatch leaves out `isolation`.
`isolation: "worktree"` raises a question, not a refusal: say yes only when the agent needs a tree of its own (`jj-version-control` §"Worktree interop").
By default an agent runs neither jj nor git and does not change the tracker; the orchestrator routes its edits when it returns.

Example for the brief: "Edit only `<paths>`; others edit the same checkout. Do not run jj or git and do not change any tracked issue. I route your changes into `<chain>` when you return."

## Handing over

Return the chain's ref and the evidence for it.
Publishing and landing follow `git-stacked-pr-integration` §"Queue authorization"; the default branch is neither moved nor pushed as a shortcut around a queue.
When the work is complete, set the Linear story to done and archive the OpenSpec change, or close the tracked issue and name the commit.

No direnv step is needed: all chains share the root's environment.
