# Guide

Run the linter first, or just one server will be checked.
A command the reader runs is code: `just lint`, `just docs build`, `just docs` and `just c`.
A dangling one is still code: `just no-such-recipe`.

```bash
just lint
$ just check-fast
nix develop -c just lint
prek run --all-files && just lint
cd . ; just lint
(just lint)
echo "just lint"
just docs-test-*
just --list
just docs missing
# Minimal context (just one server)
just gone  # a comment naming `just lint`
```

Make sure the Makefile is there, and make sure of it: `make verify` passes, `make no-such-target` does not.
Another Makefile is not judged: `make -C other elsewhere`, `make --file=other.mk elsewhere`.

```bash
make -n VERIFY=1 verify && make bootstrap
echo "make sure"
(make gone-target)
```

An allowance excuses only its own file: `make test` and `just test` fail here.
An assignment is no target: `make TOOLS` and `make CACHE`.
