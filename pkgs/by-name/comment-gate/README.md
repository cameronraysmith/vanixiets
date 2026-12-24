# comment-gate

The comment gate fails a change whose added comments carry content that belongs elsewhere; `comment-gate --help` lists its modes.

In a jj checkout with nothing staged in git, the comment gate's hook judges the added comments in the unrouted edits of the files prek passes it (the working tree against git's `HEAD`, the join), so `prek run --files <your paths>` judges your own unrouted comments, while `just lint` judges every unrouted edit in the tree and so fails on another session's unrouted comment, naming its file.
`just comment-gate <change>` judges a change once it is routed into its commit, and `just publish` runs the same gate on every commit it publishes and refuses one the gate blocks.
