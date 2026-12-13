---
title: Tern viewer settings
created: 2026-12-13
---

## Tern viewer settings

`default.nix` is the viewer aspect for [Tern](https://docs.stencil.so/tern/): on each host `flake.lib.tern.hosts` marks as a viewer, it merges the declared keys of Tern's `settings.json` through `managedConfigs` and exposes Tern's configuration, state, cache and Carly directories as read-only `vanixiets.tern.*` options.
It installs no Tern package.
On the Macs Tern is `/Applications/Tern.app`, which updates itself; on a Linux viewer it is the `/nix/var/nix/profiles/tern` profile that `just host tern-install` sets, launched by the desktop entry and PATH entry declared here.

## Hazards

### After a Tern update on a Mac, restart Tern's sessions

Doing this ends every background service a session started, such as a file monitor or a local web server, and each must be restarted by whoever owns it.

After Tern.app updates itself, programs that the previous Tern started keep running under the previous Tern's session daemon.
macOS then refuses them access it grants to Tern: reading folders it protects, such as `~/Downloads`, fails with "Operation not permitted", and the microphone delivers silence.
Programs started after the update are not affected.

Restart session daemon in Tern's menu and `tern restart` do not fix this.
Both hand the panes to the new daemon, but the programs in them stay children of the old one.

What fixes it is Stop Sessions in Tern's menu-bar menu, then reopening Tern.
Every pane comes back under the new daemon, and Tern runs `omp --restore <session>` in each pane that held an omp session, so those sessions resume with their own ids (`tern docs concepts/lifecycle`, "Daemon restart and upgrade").

The likely cause, inferred and not confirmed, is that Tern on these Macs cannot register its launch agent `so.stencil.tern.daemon`: `~/Library/Logs/Tern/tern-daemon.log` records the registration failing with "Invalid argument".
Without that agent, an update starts the new daemon as a child of the old one, which stays behind.
No setting here fixes it, and it recurs at each Tern update.

On a Linux viewer macOS's protections do not apply, but a running Tern keeps its old version until its session daemon restarts after `just host tern-install`, as the recipe's last line says.
