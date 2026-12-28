# tlx

A model checker for TLA+ specifications, built from [tlaplus-x/tlx](https://github.com/tlaplus-x/tlx).

```bash
tlx check -tlc -workers 1 -config Model.cfg Model.tla
```

The exit status is 0 when the model holds, 12 for a broken invariant and 13 for a broken liveness property.

We use `-tlc`, which aims at TLC's verdicts and state counts; when a liveness property fails, the count can still differ from TLC's.
Without it tlx may merge states by reductions of its own.

## A model is a program

A model that uses `IOExec` or `IOEnvExec` (or their `Template` forms) from the `IOUtils` module runs any program it names, as the user who runs tlx.
Read a model from outside, and the modules it extends, before running it.

## The C compiler

tlx compiles a model with its built-in compiler.
When a search lasts longer than about 1.5 s and `cc` (or `$CC`) is on PATH, it also builds generated C and caches it in `~/.cache/tlx`.
Without a C compiler it stays on the built-in one.
The package wraps none in.

## Upstream and new releases

The repository belongs to the GitHub organisation `tlaplus-x` and names its maintainers only as "The tlx authors"; most of its commits are by the account `kylezh`.
It is not the `tlaplus` organisation, which publishes TLC.

Releases come every few days, so Renovate opens a pull request for one only after someone approves it on the Dependency Dashboard (`modules/lib/renovate-rules.json`).
Read the source diff between the pinned and the new release before relying on the new one's verdicts.
The package test runs three configurations of one small model, and may not notice a changed liveness check.
