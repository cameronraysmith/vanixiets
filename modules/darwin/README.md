# nix-darwin aspects

This folder has the modules that only Macs take.
People work on these Macs, so read this before you try a module on one.

## Changes that need the owner's approval

No live step with system-level effects runs on a person's Mac (stibnite, argentum, rosegold, and the MacBook that takes the reserved name blackphos) without the repository owner's explicit go for that step.
A task whose verification is such a step cites that go.
A system-level effect is one that reaches beyond the acting account's own home, preferences and keychain: another account, privacy grants, the system's accounts and groups, launchd's system domain, `/etc`, or the boot.
A passing darwin [clone test](../vm-tests/darwin/README.md) may stand in for that go once clone tests exist and one covers the step; today none does.
