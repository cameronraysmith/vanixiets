# The build service

nixbot builds every proposed change before it is merged, and publishes what `main` has after the merge.
It runs on magnetite, and its page is `https://nixbot.scientistexperience.net`.

| You want to | Go to |
|---|---|
| find out why a check failed | [When a check fails](how-a-change-is-checked-and-merged.md#when-a-check-fails) |
| know why nothing for macOS is merged | [Checks for macOS](#checks-for-macos) |
| build on another computer | [Build on another computer](#build-on-another-computer) |
| repair it | [When it does not work](#when-it-does-not-work) |

## What it builds

It builds the flake's `checks` for two systems, `x86_64-linux` and `aarch64-darwin`, and every one has to succeed.
Successful builds go to our binary cache, from which every computer downloads them instead of building them again.

`flake.lib.nixbotProjects` in `modules/nixos/nixbot.nix` names the repositories that it builds.
To add one, name it there, and give nixbot's GitHub App access to it at GitHub.
A project that is no longer built stays in the list, switched off, because nixbot deletes one that it does not find, with all its logs.

## Who builds what

| Work | Computer |
|---|---|
| everything for Linux | magnetite |
| everything for macOS | stibnite, sent there by magnetite |
| tests that start a virtual machine | pyrite |

The builds on a Mac run in the background, so that whoever works on it keeps the processor and the disk.

### Checks for macOS

A check for macOS can run only on a Mac, and all of ours are laptops.
While stibnite sleeps or is away, a change with a new check for macOS cannot be built, so it is not merged.
The next one is built as soon as the Mac is back.

In an emergency, a commit that sets `attribute = "checks.x86_64-linux"` in `nixbot.toml` leaves out the checks for macOS, beginning with itself.
Take it back afterwards.

## Build on another computer

From our Macs and servers, Nix sends a build to the computer that can do it.
You need no option for that:

```bash
nix build .#packages.x86_64-linux.<name>
```

Nix copies what the build needs to the other computer, and the result back.
A computer that does not answer is skipped after about 5 seconds.
If no other can do the work, the build fails with `missing system features` or says that it needs another system.

To leave the result on the other computer, build in its store:

```bash
nix build --store ssh-ng://magnetite.sciexp.internal .#packages.x86_64-linux.<name>
```

That suits a computer that keeps nothing, such as a container.

`modules/clan/inventory/services/nix-builders.nix` says which computer sends work to which.

## When it does not work

On magnetite:

```bash
systemctl status nixbot
sudo journalctl -u nixbot --since -1h
```

`sudo systemctl restart nixbot` is safe: the pull requests are still there, and [the queue](how-a-change-is-checked-and-merged.md#the-queue-stands-still) may need a push afterwards.

Its memory is limited, so only some evaluations run at the same time, and your own `just check-fast` on magnetite waits for its turn.
The alerts about it are `IetsEvaluationUnhealthy`, `MainNotJudged` and `MergeQueueDeaf`, under [Checking and merging](../when-something-is-down/alerts.md#checking-and-merging).

Its version and settings come from `modules/nixos/nixbot.nix`, and magnetite takes a change there with the next [release](release-to-the-servers.md).
