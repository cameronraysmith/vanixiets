---
title: Tern viewer settings
created: 2026-12-13
---

## Tern viewer settings

`default.nix` is the viewer aspect for [Tern](https://docs.stencil.so/tern/): on each host `flake.lib.tern.hosts` marks as a viewer, it merges the declared keys of Tern's `settings.json` through `managedConfigs` and exposes Tern's configuration, state, cache and Carly directories as read-only `vanixiets.tern.*` options.
Where the home has Zed, "Open in external editor" starts it by its path in the store: nixpkgs' package on Linux, and on a Mac the package `zeditor`, which starts the Zed.app that Homebrew installed.
On a Linux viewer the aspect installs the `stencil-tern` package and its desktop entry, so a new Tern arrives with the host's deploy.
On the Macs Tern is `/Applications/Tern.app`, which updates itself and which this aspect does not install.

## Common pitfalls

### A Tern update on a Mac restarts every pane

Tern.app installs a downloaded update when it quits, or at Restart to Update.
Tern 1.0 then restarts its session daemon under the new version by itself: every pane comes back, but the program in it is started again.
An omp session resumes with its own id, because Tern runs `omp --restore <session>` in its pane (`tern docs concepts/lifecycle`, "Daemon restart and upgrade").
A background service a session started, such as a file monitor or a local web server, ends and must be restarted by whoever owns it.

After an update, a program in a pane may be refused access macOS grants to Tern: reading `~/Downloads` fails with "Operation not permitted", or the microphone delivers silence.
As happened after updates before 1.0, it then still runs under the previous version's daemon.
Stop Sessions in Tern's menu-bar menu, then reopening Tern, fixes that; Restart session daemon and `tern restart` do not, because they leave the programs under the old daemon.

### A window is refused although the login key is declared

On pyrite and stibnite a window attaches with crs58's login key, which its computer's Bitwarden agent offers.
A host examines only the first 16 keys a window offers, and a computer's own Tern key can come before the agent's, so the login key must be among the first 15 of `ssh-add -l`.
The host's Tern log then says "no offered key may log in" and counts the keys it ignored: `journalctl -u tern-remote` on pyrite, `~/Library/Logs/tern-remote.log` on stibnite.
Archive unused SSH keys in Bitwarden, which stops the agent offering them, or unlock the vault if it offers none.

### A deploy does not restart a running Tern on Linux

A running Tern keeps its old version until its session daemon restarts, from Tern's tray menu or by quitting and reopening Tern.
