---
description: vanixiets, the README sections to read before four kinds of step, and how a change is published and checked.
---

Read the named section before you do one of these:

- a step on a person's Mac that reaches beyond your own account: "People's Macs" in `modules/darwin/README.md`. It needs the owner's word for that step.
- an evaluation of many attributes, on any host: "Evaluators" in `modules/lib/README.md`
- a build that you start in a shell on a server: "The build lock" in `modules/nixos/README.md`
- a test in a virtual machine or a container: "Where a runtime test runs" in `modules/vm-tests/README.md`

Publish a change with `just publish`, as `pkgs/by-name/vanixiets-publish/README.md` says.
In a checkout that other sessions use too, check only your own files, with `prek run --files <paths>`. `just lint` rewrites the unfinished files of the others.
Before you change a check, read the skill `preferences-nix-checks-architecture`; before you change Nix code, `preferences-nix-development`.
