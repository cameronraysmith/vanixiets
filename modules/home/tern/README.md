---
title: Tern viewer settings
created: 2026-12-13
---

## Tern viewer settings

`default.nix` is the viewer aspect for [Tern](https://docs.stencil.so/tern/): on each host `flake.lib.tern.hosts` marks as a viewer, it merges the declared keys of Tern's `settings.json` through `managedConfigs` and exposes Tern's configuration, state, cache and Carly directories as read-only `vanixiets.tern.*` options.
On a Linux viewer the aspect installs the `stencil-tern` package and its desktop entry, so a new Tern arrives with the host's deploy.
On the Macs Tern is `/Applications/Tern.app`, which updates itself and which this aspect does not install.

## Hazards

### A Tern update on a Mac restarts every pane

Tern.app installs a downloaded update when it quits, or at Restart to Update.
Tern 1.0 then restarts its session daemon under the new version by itself: every pane comes back, but the program in it is started again.
An omp session resumes with its own id, because Tern runs `omp --restore <session>` in its pane (`tern docs concepts/lifecycle`, "Daemon restart and upgrade").
A background service a session started, such as a file monitor or a local web server, ends and must be restarted by whoever owns it.

If a program in a pane is refused access macOS grants to Tern after an update (reading `~/Downloads` fails with "Operation not permitted", or the microphone delivers silence), it still runs under the previous version's daemon, as happened after updates before 1.0.
Stop Sessions in Tern's menu-bar menu, then reopening Tern, fixes that; Restart session daemon and `tern restart` do not, because they leave the programs under the old daemon.

### A deploy does not restart a running Tern on Linux

A running Tern keeps its old version until its session daemon restarts, from Tern's tray menu or by quitting and reopening Tern.
