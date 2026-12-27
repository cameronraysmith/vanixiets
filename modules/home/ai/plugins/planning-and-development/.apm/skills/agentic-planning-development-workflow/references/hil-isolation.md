# Isolation of the HIL apply phase in a jj checkout

At the apply step the bridge calls superpowers:using-git-worktrees, which creates a git worktree for the change.
In a jj checkout with a development join that is not the default, so choose before that skill does.

## The development join is the default

The unit's work goes onto its own chain inside the one working copy, and no separate tree is created.
`jj-version-control` has the join, its invariants and the commands.

Several writers in the shared working copy are no reason for a tree of their own as long as the orchestrator can serialize them: `jj-version-control` §"Coordinating concurrent sessions on one join".

## When a separate tree is right

Only when the work needs one of its own:

- an external agent framework drives its own process against the repository,
- a long build must not see edits that go on meanwhile,
- two states are compared side by side.

Whether a change has such a need is a property of the change, so confirm the choice at the apply gate from its Risks and Open Questions.
Read `jj-version-control` §"Worktree interop" and the page it names before you create or remove a tree.
They describe the choice between a jj workspace and a git worktree, who owns a branch, how work comes back, and which git commands destroy work in the shared checkout.

## Where the harness asks first

A harness can have hooks that ask before `git worktree add`, EnterWorktree, or a subagent with `isolation: "worktree"` in a jj checkout.
Say yes only in the cases above.
With permission prompts bypassed the question may not appear, and the choice is still yours to make.

Where the harness's WorktreeCreate hook supports `CLAUDE_JJ_WORKSPACE_ISOLATION=1`, that setting makes it create a jj workspace instead of a git worktree.
In a flake repository use that only if `jj git colocation status` inside the workspace says it is colocated, which jj 0.46.0 and later do by default from a colocated checkout.
Without `.git`, flake evaluation there copies ignored files into the store and has no revision.

## Commits and integration

The orchestrator routes every commit onto the unit's chain; the bridge's flow of subagents that commit and open a pull request by themselves does not run unattended.
Content leaves `@` only downward into a chain.
Never describe or move `@` itself: it is the empty `[wip]` on the join that every session writes into (`jj-version-control` §"Diamond invariants", (iii-b), and §"Routing to a chain: append vs amend").

superpowers:finishing-a-development-branch would open a pull request at the end.
Do not let it: reaching In Review opens none.
Whether and how the chain is integrated, by rebase onto main or by a pull request, is the person's decision (`jj-version-control` §"Integration strategies at completion").
