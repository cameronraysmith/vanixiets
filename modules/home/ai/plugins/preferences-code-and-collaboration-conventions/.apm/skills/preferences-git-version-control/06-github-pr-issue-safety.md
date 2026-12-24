# GitHub PR and Issue creation safety

What a PR or issue publishes is hard to take back, so creating one requires a careful workflow to avoid unwanted records:

- PR and Issue titles and descriptions can be edited after creation, but an edit does not recall the notification already sent, and earlier versions of a description stay readable until someone deletes each revision from its edit history
- A PR cannot be deleted without GitHub Support, and an issue only by an admin or owner

Leave the description empty at creation and use a title the person has seen, then add the description as a comment after human review.

## PR creation protocol

Create PRs in draft mode with a title the person has seen and an empty description:

```sh
gh pr create \
  -d \
  -a "@me" \
  -B main \
  -t "[conventional commits-formatted terse PR title]" \
  -b ""
```

After creation, provide follow-up commands for human review:

- If the title needs a change, update it using `gh pr edit <number> --title "conventional: commits format"`
- Add actual description as second comment using `gh pr comment <number> --body "markdown description"`
- Leave the PR description empty; the comment carries the description, because a comment can be deleted
- Wait for user approval before executing

## Issue creation protocol

Apply identical safety patterns to `gh issue create`:

- Create with a title the person has seen and an empty body
- Provide follow-up commands for any title change and for the comment-based description
- Leave the Issue description empty, for the same reason

## Cross-reference safety

References to other repositories' issues and pull requests follow `preferences-style-and-conventions` §Forge and tracker text.

## Uncertainty protocol

When uncertain about any aspect of PR or Issue creation:

1. Pause execution
2. Present the proposed creation command with its title and an empty description
3. Show intended title and description separately
4. Provide follow-up commands for mutable field updates
5. Await user confirmation

This keeps the description out of the parts of GitHub that are hard to delete while preserving user control over the comment that carries it.

## See also

- [`SKILL.md`](SKILL.md) — top-level git version control principles, glossary, and routing index
- [`05-commit-workflow.md`](05-commit-workflow.md) — atomic commit workflow operational recipes
