# clan-update-ask

`just host update-ask <host>` deploys origin's `main`, as fetched when the command runs, to one host by hand under a root key, and uploads the host's stored machine key.
[Deploy delegation](../../../packages/docs/src/content/docs/development/operations/deploy-delegation.md) describes the hold it writes and what it refuses.

A checkout whose working tree predates `--from-main` still has the old recipe, which runs the program of its local `origin/main` directly; when that `origin/main` predates the fetch too, the deploy gets neither the fetch nor the floor and nothing says so.
The protection starts at the first checkout whose working tree has the recipe with `--from-main`.
