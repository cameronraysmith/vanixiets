---
title: Releasing to the servers
description: "The operator's runbook for releases: how to release, deploy a release by hand, answer each post, take a server or a release back, change keys, and start or stop a server following releases."
---

A merge changes no server.
You release a merged commit by signing it with a release key, which lives on a security key, and pyrite, cinnabar and magnetite then take it by themselves, all at once.

**When to release.** Once a week is a good rhythm, and whenever you want a merged change on the servers.
Every morning something waits, the post `ReleaseAwaited` on `fleet-alerts` says how many merges, and since when.

**If you do nothing**, the servers keep what they run, for weeks if need be.
They get no security updates by this way meanwhile, and the next release grows.

**The normal path:**

1. Lock pyrite's screen and leave it on mains power.
2. Plug in one security key and run `just release`.
3. Read the list. Pressing Enter stops here with nothing signed, so this is also how to look at what waits.
4. Type `yes`, enter the key's FIDO2 PIN and touch the key.
5. Nothing more. Each server takes it within minutes, once its own rules allow. The page "Host deployments" in Perses shows which server runs it, and a server that refuses it posts why.

| You want to | Go to |
|---|---|
| put merged work on the servers | [Release](#release) |
| have it on a server now | [Deploy by hand](#deploy-by-hand) |
| answer a post | [What each alert means](#what-each-alert-means) |
| know why a server does not move | [A server that does not take a release](#a-server-that-does-not-take-a-release) |
| undo something | [Roll back a release](#roll-back-a-release) |
| leave one server alone | [Exclude a server from releases](#exclude-a-server-from-releases) |
| change a key | [Replace a machine key](#replace-a-machine-key), [Change the release keys](#change-the-release-keys) |
| start or stop a server following releases | [Enroll a server](#enroll-a-server) |
| the same for a Mac | [Enroll a Mac](#enroll-a-mac) |

## Release

1. Plug in one security key, and only one.
2. In orbifold's `platform/vanixiets`, run:

   ```bash
   just release              # the newest merged commit that was built
   just release <commit>     # that commit instead
   ```

   Every server takes the release as soon as it can, and none has tried it first.

3. Read the list. Its first line names the release's number, the same as on the dashboard, and its commit.
   Below it stands every commit the release adds to the current one, the newest first.
   Updates made by Renovate and the flake updater come last, and only the newest 15 of them are shown.
   If a line there speaks of keys, signers and hosts, do what [Lines about keys and signers](#lines-about-keys-and-signers) says before you go on.
4. Type `yes`. Anything else stops, with nothing signed.
5. Enter the key's FIDO2 PIN when asked, not its PIV or OpenPGP one, and touch the key when it blinks. The PIN is asked for twice: to read the key, and to sign.

The last line says `release … is on deploy`, the branch the servers read.
A release needs no build service, only commits it has already built.

Merge nothing from the signature until magnetite runs the release.
magnetite waits for a publication that follows a merge, and for up to ten minutes for running builds if the release restarts something they need.

A release covers every merge up to its commit. You cannot leave one out of the middle.
You may skip merges at the end by naming an older commit, but never one older than the current release.
If the build service is down, or a commit is still building, that commit is not offered.

### Lines about keys and signers

Before every release, `just release` compares the keys, signers and hosts of the new commit with those of the current release.
It prints nothing when they are equal and no file that holds them has changed.
Otherwise one or more of these lines stand under the list of commits:

| Line | Meaning | Do |
|---|---|---|
| `CHANGES KEYS OR WHO MAY RELEASE: <names>` | Each name is `sops/` or `vars/`, where some file changed, or a value that is different, new or gone, such as `fleetConvergence.signers`, whichever file sets it. Any change under `sops/` and `vars/` counts, because those files are encrypted and cannot be compared by meaning. After ten names the line gives only the number of the others. | Find the commit that made each change, and release only if you know why it was made. |
| `<files> changed; the keys, signers and hosts are the same, the rest of the change is for review` | A file that holds these values, or that computes from them what a server accepts, changed, and the values are equal in both commits. What was not compared is the functions, which also decide what a server accepts, and the texts that only explain a value. | Read the changes to these files as you would any other. |
| `CHANGES KEYS OR WHO MAY RELEASE: could not be compared (<reason>): <files>` | The values are unknown, because Nix could not evaluate one of the two commits, was not done after two minutes, or is missing. When none of the files that usually hold the values changed, the line ends in `; no file that usually holds them changed` instead of naming files. | Remove the cause and run the command again, or read the changes yourself. If the reason is an error in the new commit itself, do not release it: the servers could not evaluate it either. |

To see the changes to the files that usually hold these values, in a clone of `sciexp/vanixiets` with the two commits that the list names:

```bash
git diff <current release's commit> <new commit> -- sops vars modules/lib/fleet-convergence.nix modules/system/fleet-convergence.nix 'modules/home/users/*/meta.nix'
```

If this shows nothing for a value that the line names, another file sets it: look through the whole difference, without the paths.

The values compared are those of `flake.lib.fleetConvergence` and every user's `meta`.
They include settings that are neither a key nor a signer, such as the time limit for running builds, and the names of functions, so a changed setting or a new function prints the first line too.
The comparison takes a few seconds, and up to a minute when Nix has to download the flake's inputs.

These lines do not cover everything that decides which release a server accepts.
`modules/system/fleet-convergence.nix` computes a part of it for each server from these values, so a change to that file prints the line about a changed file, without saying what the servers will accept.
The machine checks, which a commit has to pass before it is proposed, compare what each server's configuration accepts with the signers in `flake.lib.fleetConvergence`.

To see the current release:

```bash
gh api repos/sciexp/vanixiets/commits/deploy --jq .commit.message
```

The `Main:` line names the released commit.

### When each server takes a release

| Server | Takes the release |
|---|---|
| pyrite | on mains power, once its screen is locked or nobody has used it for 30 minutes |
| cinnabar | as soon as it sees it |
| magnetite | once nixbot has no step, such as a publication after a merge, running or waiting. If the release restarts something that builds need, it also waits for running builds, ten minutes at most |
| argentum, rosegold | on mains power, also while somebody uses it or nobody is logged in |
| stibnite | on mains power, also while somebody uses it, once crs58 is logged in at the desktop |

No server waits for another, not even for one that rejected this release or an earlier one.

`ConvergenceBehind` names a server that has not taken a release after 4 hours, or pyrite or a Mac after 24 hours switched on.
A laptop's time asleep does not count, apart from the minute or so in which a closed Mac on mains power wakes about every quarter of an hour.
That includes a server that still waits for running builds or for its user to leave: neither is on the daily list of waiting servers, so a morning without that list does not mean that nothing waits.
Only a server that is held, or that waits for a push deploy or for its machine key, is on that list instead.

Posts from the other servers may be lost while cinnabar switches, because it runs ntfy.

After it takes a release, a server checks itself for about a minute: no newly failed unit, telemetry running, GitHub and the binary cache reachable.
A unit that failed only for a moment while the release was switched to does not fail the check, if it works again within a minute and a half after that.
It counts as working once it has run for 15 seconds without failing again.
Anybody may log in to or out of the server meanwhile, also in the middle of the switch.
The check leaves out what such a login or logout made fail.
It still counts a service that failed, and a user's own service that the release breaks, whether that user is logging out or not.

If the check fails, it goes back to the system it ran before.
If it restarts before the check has passed, it also starts the earlier system.
A release that succeeds posts nothing.

A release may leave a server's system as it is.
That server then changes nothing and runs no health check.

### What does not wait for a release

Releases are a rule about servers. These still follow every merge to `main`:

- the documentation site;
- the package releases, with their version tags and notes.

Only the hosts that `just release` names take a release by themselves; a Mac that only watches releases waits for you.

- `just host update-ask <host>` brings argentum or rosegold to the signed release without waiting for its turn.
- `just activate --main`, on the Mac itself and in orbifold's `platform/vanixiets`, runs what is not released yet.
  The Mac's deploy record then names that commit, so a Mac that follows releases takes no older one.
  A changed working copy, or a commit that the servers' repository does not have, keeps releases away for 24 hours instead, or until you activate `main`.
  So does closing the window while it asks for your yes: answer no instead.
- `nix run .#darwin -- <host> . --ask`, in the same directory, still activates the Mac when `just activate` stops before the activation.
  It takes the files as they stand there, and the record then names the system but not its commit.
  When the activation itself cannot write the record, this stops too.

Do not activate from the public repository's `main`: robots merge there before anybody has judged a commit.

### A change two servers must agree on

Servers take a release minutes apart, or longer when one is away, in use or building, so for that time they run different ones.
If two servers must agree on a setting or a shared secret, do one of these:

- Use one release, if they may disagree until the last one has taken it.
- Use two releases. The first makes both accept the old and the new value. The second drops the old one, once both run the first.
- Use one release, and [deploy it by hand](#deploy-by-hand) to both, one right after the other.

## What each alert means

These come on the ntfy topic `fleet-alerts`, which your phone follows:

| Post | Meaning | Do |
|---|---|---|
| `<server> rejected main …` (high) | The release failed its check there. The server is back on its earlier system and never takes that commit again. | Read the reason in the post. Merge a fix or a revert, and release it. If the reason says `switch inhibitor`, see [A release that needs a restart](#a-release-that-needs-a-restart). |
| `<server> FAILED to roll back main …` (urgent) | The release failed its check there, and the server is not back on its earlier system, or only in part. The post says what it runs and what a restart boots. | If the post says that a restart boots the earlier system, restart the server. Otherwise deploy to it by hand. Read the rollback watcher's log there for the reason. |
| `<Mac> has not finished activating main …` (high) | The Mac began to activate the release two hours ago and has not ended, usually because an installer that Homebrew started hangs. Nothing was returned, and nobody watches it any more. | On the Mac, end the installer that still runs. Then activate the Mac by hand, as [Enroll a Mac](#enroll-a-mac) says. |
| `<server> refuses to deploy main …` | The server has turned the release down for over an hour. It is not broken. With high priority and the word `other-files` it comes at once: the release is not what it says. | Find the word after the time in [the table below](#a-server-that-does-not-take-a-release). |
| `<server> could not set main … as the boot default` (high) | The release runs and is healthy, but a restart may bring back the earlier system. | Nothing at first: it tries again every 5 minutes. If it goes on, read the reason in the post. Avoid restarting it until then. |
| `ConvergenceHeldOrWaiting` (daily, 09:00 New York) | The servers that take no release now, with the reason for each. | Nothing for a hold you want. For the others, see the table below. |
| `HandDeployUnfinished` | A deploy by hand has not reported its end for over 3 hours. Until it does, the server takes no release and no other deploy. | Ask the person the post names. See [A deploy by hand that never ended](#a-deploy-by-hand-that-never-ended). |
| `ReleaseAwaited` (daily, 09:00 New York) | Merges wait for you to release them. | `just release`, or nothing if you wait on purpose. |
| `ConvergenceBehind` | The server should have the release by now and does not. No hold, missing push deploy or missing machine key keeps it back. | On the server, read the end of `/var/log/fleet-converge-gate.log`. Look first whether it still waits for its own conditions: magnetite for the end of a step at nixbot and, for some releases, of running builds, pyrite for a locked or idle screen and mains power, a Mac for mains power, and stibnite also for crs58's login. Otherwise run `sudo comin status` too. [Deploying it by hand](#deploy-by-hand) brings the server up to date meanwhile. |
| `ConvergenceWaitingForKey` | The release names a machine key the server does not have. | See [`machine-key`](#a-server-that-does-not-take-a-release) below. |
| `DeployHeadUnverified` | The newest commit on `deploy` is not a release you signed. The servers refuse it. | See [A commit on `deploy` that is not yours](#a-commit-on-deploy-that-is-not-yours). If you have just begun to sign with a new key, deploy magnetite, and the alert ends. |

## A commit on `deploy` that is not yours

`DeployHeadUnverified` names it. No server runs it, it holds nothing up, and there is nothing to do at once.

Your next `just release` lists every such commit, goes on top of them and carries nothing of their files. The alert then ends.
To end it sooner, run `just release` without anything new to release: it signs the current commit again.

If the alert is still there after that release, or comes back, something keeps writing to the branch.
Then find out what: look at the branch's commits on GitHub and your security log there. Only your GitHub credential and the App can write the branch, and `just release` pushes only what you signed.
Agent sessions on your Mac hold that credential too, so such a commit can come from one of them. It reaches no server.

Never move `deploy` back to be rid of the commit. The servers would refuse the branch until comin is started again on each.

### No commit on `deploy` is signed by a listed key

`just release` then says that it sees no release and cannot tell whether the commit it offers is older than what the servers run.
That is expected right after you replaced a release key. If you replaced none, answer `no` and ask.

## A server that does not take a release

The word stands in the post, and in `/var/log/fleet-converge-gate.log` on the server after `refused:`.

| Word | What it waits for | Do |
|---|---|---|
| `hold` | The end of a hold. The post names who set it and until when. | Wait, or [end the hold](#end-a-hold). |
| `needs-push` | One deploy. The server has no record of which commit it runs, for example after a reinstall. | Run `just host update-ask <server>`. Once is enough. |
| `machine-key` | Its key. The release names a machine key the server does not have. | If you replaced the key, run `just host update-ask <server>` with a root key plugged in. If nobody did, find out who changed `sops/machines/<server>/key.json` before anything else. |
| `machine-key-unknown` | A key that can be compared. Either the server's own key file or the release's `key.json` cannot be read. It does not pass by itself. | See [below](#machine-key-unknown). |
| `off-main`, `unproposed` | The commit on `main`, or on `deploy-proposed`, as the server last fetched them. It looks again every minute. | Wait 10 minutes. If it goes on, find out how that release was made, and release a proposed commit. |
| `unproven` | Those branches, which it cannot read in its own copy of the repository. It looks again every minute. | If it goes on, look at `sudo comin status` on the server. |
| `other-files` | A newer release. This one does not hold the files of the commit it names. It is posted at once, with high priority. | Release nothing until you know how it was made. `just release` never makes one like it. Then release the commit again. |
| `trailer` | A release that names its commit of `main`. This one names none, or more than one, because it was made by hand. | Release the commit with `just release`, which writes the line `Main:`. |
| `rejected` | A newer release. This one failed here before. | Merge a fix or a revert, and release it. |
| `backward` | A release that contains what it runs. The server runs a newer commit than the release, usually after a hand deploy. | Release that commit or a newer one. |
| `watcher`, `activating`, `deploying` | The end of a deploy that is under way. | Wait. A watcher ends by itself; the post says how to end one that does not. |
| `no-watcher` | The rollback watcher, the program that would bring the server back. It did not start, and the server takes no release without it. It tries again every minute. | Read what the watcher said: on a Mac the lines before this one in the same log, on a server `journalctl -u fleet-converge-gate`. If the release already mends that, [deploy it by hand](#deploy-by-hand). |
| `nixbot-step` | The end of a step at nixbot, such as a publication (magnetite only). The restart could cut it off, and nixbot does not finish it then. | Wait. If one hangs, stop it on nixbot's page. |
| `nixbot-busy` | The end of the builds that run (magnetite only). The release restarts something they need. Builds that only wait do not count. It lasts ten minutes at most, counted from the first `nixbot-busy` or `nixbot-step`. | Wait. nixbot begins the builds that the restart cuts off again. A build that fails because of the restart is not repeated: queue its pull request again. |
| `nixbot-unknown` | An answer (magnetite only): nixbot's metrics, or what the release would restart. It does not pass by itself. | If the text names `dry-activate`, run that command by hand as root on magnetite. Otherwise see whether nixbot runs there. |
| `laptop-active` | A locked screen or 30 idle minutes (pyrite only). | Lock pyrite's screen, or [deploy the release by hand](#deploy-by-hand). |
| `laptop-battery` | Mains power (pyrite and the Macs). | Plug it in. |
| `no-session` | A login at the Mac's desktop. The log names whose home needs it. | That person logs in there. |
| `record` | A deploy record it can read. | See [A server started from an older generation](#a-server-started-from-an-older-generation). |
| `observe-only` | Nothing. It only watches releases for now. | See [Enroll a server](#enroll-a-server) or [Enroll a Mac](#enroll-a-mac). |

`deploy-proposed` is the servers' only record that a commit was green.
Only the App may write that branch, and GitHub's rule forbids moving it back or deleting it: keep that rule.
Every commit proposed there counts, not only the newest.
If that branch or `main` is ever started anew, sign the release again.

### No reason given, only `ConvergenceBehind`

`ConvergenceBehind` names the server, and the log on it has no `refused:` for the release. Two things look like this:

- **The server could not evaluate the release.** `sudo comin status` shows the error. The server does not try the same release again by itself.
- **The log says `comin does not deploy`.** Someone deployed something else to the server since it last took a release, and the new release has the same system as that earlier one.

In both cases, [deploy the release by hand](#deploy-by-hand), or release something newer that changes the server.

### `machine-key-unknown`

No alert carries this name. You learn of it from the `refuses to deploy main` post, after an hour.

1. On the server, as root, run `age-keygen -y /var/lib/sops-nix/key.txt >/dev/null`. It prints nothing when the key file is good.
2. If it fails, install the key again with `just host update-ask <server>` and a root key.
3. If it is good, look at `sops/machines/<server>/key.json` on `main`. When someone deleted or broke it, restore it, merge and release.

### End a hold

As root on the server, first read which hold is active: its `hold`, who set it and until when.

```bash
grep '"kind":"hold"' /var/log/deploy-record.jsonl | tail -n 1
```

It has ended already if its `until` is past, or if a later line has `"kind":"release"` and its id.
Otherwise end it, with that `hold` in the place of `<id>`:

```bash
deploy-record-append '{"host":"<server>","kind":"release","release":"<id>","by":"root on <server>"}'
```

Leave the hold of a hand deploy that still runs: without it the next release would switch the server at the same time.

The hold of a [repair by hand](/development/operations/break-glass-recovery/#repair-a-server-from-a-clone-on-your-disk) stays after the repair, for 72 hours. End it once a release exists that contains the repair; earlier, the next release brings the fault back.

#### A deploy by hand that never ended

`HandDeployUnfinished` names the server, the hold and the person.

1. Ask that person whether the run still goes on, in the terminal it was started from. If it does, leave it alone: it would switch the server beside the next deploy.
2. Only once you know that it has ended, release the hold. The post holds the command, to run as root on the server. If it says that the record holds an unusual id or server name, it gives none: paste nothing from it, and first find out who wrote that line in `/var/log/deploy-record.jsonl` there.

## Roll back a release

**On every server.** Revert the change in a pull request, merge it and release it.
A release only goes forward, so the revert is a new release.
This is the same for a release that failed and for one that works but that you no longer want.

**On one server, now.** Put an older released commit on it, from a clone that has it:

```bash
just host repair <server> <older commit>
```

It stays there for 72 hours, by [the hold that the command sets](/development/operations/break-glass-recovery/#repair-a-server-from-a-clone-on-your-disk).
Release the revert before then: once the hold has ended, the server follows releases again.

**On the server itself.** As root:

```bash
nixos-rebuild switch --rollback
```

This goes back one release, and the next release replaces it unless you [set a hold first](/development/operations/when-something-is-down/#then-go-back).
The server does not take the same release twice, so `ConvergenceBehind` may fire until you release something newer.

An older generation opens its secrets with the machine key of its time.
A server's key file keeps the current key and the one before it.
Once a key is no longer in that file, generations from its time start without their secrets, so go back by a release instead.

## A change to the health check

A server judges a release with the health check it already runs, and keeps using it until comin restarts.
A release and a deploy by hand each restart comin by themselves, once the switch is over.
So a repair of the health check cannot arrive by a release that the faulty check would reject:

1. Merge it, and put it on pyrite alone with `just host repair pyrite <commit>`.
2. If the change touches what the check asks an outside address, try that request from pyrite. No test in the repository asks the real addresses.
3. Do the same on cinnabar, then on magnetite, release that commit or a newer one, and [end the three holds](#end-a-hold).

The check asks the binary cache under its own name, `fleet-converge-health`. That it gets an answer does not show that Nix, which asks under another name, gets one.

## Exclude a server from releases

**For up to three days**, hold it at what you want it to run:

```bash
just host repair <server> <commit>
```

**For longer**, undo its enrollment as described in [Enroll a server](#enroll-a-server).
A pyrite that is switched off needs nothing: the others do not wait for it.

## A release that needs a restart

Some parts of a system, D-Bus for example, cannot be replaced while it runs.
A server rejects a release that changes one. The post says `switch inhibitor`, and gives the exact command for that server.

1. On the server, as root, run the command from the post. It makes the release the system the server starts from.
2. Restart the server.
3. Merge and release something newer. The server takes it, and the next server gets its turn.
4. The next server rejects the release for the same reason, with its own post. Repeat from step 1.

Set a hold first when you prepare a system for the next start and restart later, a new kernel for example.
Without a hold, `RestartChangesSystem` is posted after 20 minutes, and its advice not to restart is wrong for a restart you want.

## Deploy by hand

Use this to give a server the current release at once, or to install its machine key.

1. Plug in a root key.
2. In orbifold's `platform/vanixiets`, run `just host update-ask <server>`.
3. Read the difference it prints, and answer `y`. Anything else changes nothing.
4. Give the PIN and one touch. If it asks for a second touch, stop with Ctrl-C.

It always deploys the newest signed release. It deploys no commit that is not released, and no older release.
If the newest commit on `deploy` is not signed by a release key, it stops before it changes anything.
It holds the server only while it runs.
If an older deploy has not finished, it gives way and prints what to check.

## Replace a machine key

A machine key is what a server opens its secrets with.
The procedure is in `pkgs/by-name/reader-reencryption/README.md`, under "Replacing one running machine's key".
In short:

1. The command makes the new key, re-encrypts the secrets and installs the key on the server. The old key stays second in the key file, so the server still opens what it runs now.
2. Merge the result.
3. Release it. Because the server already holds the new key, nothing waits.

If you see `machine-key` afterwards, step 1 did not reach the server. Run `just host update-ask <server>` with a root key.

Do not run `just host update-ask` on that server between steps 1 and 3: it installs the key the release holds, which is still the old one.

## Change the release keys

The keys that may sign a release are `steeringKeys` in `modules/home/users/crs58/meta.nix`, and nowhere else.
A server accepts the keys of the release it runs now, so one rule covers every change:

**Sign with a key that was in the list before and stays in it, until pyrite, cinnabar and magnetite all run the release with the change.**

For a fleet of your own, see [Keys for your own fleet](/guides/keys-for-your-own-fleet/).

**Add a key.** With only the new security key plugged in:

```bash
ssh-keygen-sk -t ed25519-sk -O resident -O verify-required -O application=ssh:vanixiets-steering
```

Add the line from the `.pub` file to the list, merge, and release with an old key.

**Remove a key.** Delete its line, merge, and release with a key that stays.

**One security key is lost.** Remove its key as above, signing with the other one. Then add a new one.

**Both are lost.** Make a new key, put it in the list in place of the old ones and merge.
Release that commit with the new key; the servers refuse it, because they do not know the key.
Then fetch, and run `just host update-ask` for pyrite, cinnabar and magnetite with a root key. From then on the new key releases.

A release signed with a key a server does not know yet is refused there and does no harm. The next one signed with a known key brings the server on.

## Enroll a server

pyrite, cinnabar and magnetite follow releases.
These steps bring back a server that was taken out.

1. **Add it.** Put the server in `enrolled` in `modules/lib/fleet-convergence.nix`.
   The same change edits the lists of servers and the description of "Servers" in `modules/nixos/perses/resources/dashboard-host-deployments.json`; the check `perses-config` prints what to put there.
   For magnetite, it also adds `comin.service` to `memoryBudgetUnits` in `modules/clan/services/otel-collector/schema.nix`.
2. **Deploy it.** Merge, release, and [deploy the release by hand](#deploy-by-hand).
3. **Check.** The server takes the newest release by itself, also when it runs it already. `/var/log/deploy-record.jsonl` on the server then gets a line with `"kind":"converged"`.

To let a server only watch at first, give `observeOnly` its name too: `lib.subtractLists enrolled hosts ++ [ "<server>" ]`.
It then fetches and builds each release and changes nothing, and `/var/log/fleet-converge-gate.log` says `refused: observe-only`.

**To take a server out**, take it out of `enrolled`, with the same edits undone.
Merge, release, and [deploy the release by hand](#deploy-by-hand). Until that deploy it goes on following releases.
To stop every server at once, release nothing.

## Enroll a Mac

argentum, rosegold and stibnite take releases.
These steps bring back a Mac that was taken out.
A Mac can also only watch: it then fetches each release, checks its signature, evaluates it and takes its system from the binary cache.
It changes nothing, and `/var/log/fleet-converge-gate.log` on it says `refused: observe-only`.

"Activate it by hand" below means, from orbifold's `platform/vanixiets`:

- stibnite: run `just activate --main` on the Mac itself, as soon as the change is merged.
- argentum and rosegold: release the change, then run `just host update-ask <mac>` with a root key plugged in.

1. **Let it watch.** In `modules/lib/fleet-convergence.nix`, name the Mac in `enrolled` and in `observeOnly`: `lib.subtractLists enrolled hosts ++ [ "<mac>" ]`.
   The check `perses-config` prints what to change in `modules/nixos/perses/resources/dashboard-host-deployments.json`.
   Merge, and activate the Mac by hand.
2. **Check that it watches.** After a release, its log has the line above.
3. **Let it take releases.** Delete the Mac from the list in `observeOnly`, and follow `perses-config` again.
   Merge, and activate it by hand.
4. **Check that it takes them.** After the next release, `/var/log/deploy-record.jsonl` on the Mac gets a line with `"kind":"converged"`.
   A Mac activated from `main` refuses older releases as `backward` until one contains what it runs.

**When it takes a release.** On mains power, also while somebody uses it: it does not wait for a locked screen or an unused Mac.
argentum and rosegold need nobody logged in at the desktop.
On stibnite, crs58 must be logged in there, because an agent in that home needs it. Otherwise the Mac refuses with `no-session`.
Stay logged in until it has activated the release, since the activation fails without that session.
Then the Mac checks itself and goes back to its earlier system as a server does, also after a restart before the check has passed.

**When it sleeps.** A Mac takes the newest release after it wakes, and skips those in between.
On mains power it asks macOS to stay awake while it evaluates and downloads a release.
On battery it does not, to spare the battery: it takes no release there anyway.
With the lid closed it may fall asleep in the middle all the same.
It still runs its earlier system then, and the evaluation goes on when it wakes.
If the evaluation fails, for example because the network was not back yet, comin does not repeat it until comin starts again or a newer release comes; see [No reason given, only `ConvergenceBehind`](#no-reason-given-only-convergencebehind).
Once it has begun to take the release, it holds itself awake until the release is confirmed or undone.

**What it cannot take.** macOS denies comin a new file in `/etc/pam.d`, and probably also the removal of one.
The Mac rejects such a release, and every later one with the same change, and goes back to its earlier system.
Activate it by hand once, as above; later releases then find the change made.

**Homebrew.** Every activation installs the listed casks that are missing, removes those not listed and upgrades none.
In a macOS guest, comin did this with nobody logged in, for an app and for a package whose installer calls `sudo`; macOS refused neither the installation nor the removal.
An installer that calls `sudo` gets it without a password on all three Macs.
When Homebrew fails, for example on a cask that no longer exists, the activation fails and the Mac goes back to its earlier system.
An installer that hangs is not ended: after two hours the rollback watcher posts it and stops, without returning the Mac.
End the installer that `brew` started, and then activate the Mac by hand, since part of the release may be installed.

**If comin is gone.** A Mac restarts comin after a release or an activation that changes comin's own job.
If macOS does not load the job again within a minute, the Mac has no comin, and only `/var/log/fleet-converge-signers.log` on it says so.
On the Mac, `sudo launchctl print system/com.github.nlewo.comin` then finds no service. This loads it again:

```bash
sudo launchctl bootstrap system /Library/LaunchDaemons/com.github.nlewo.comin.plist
```

**To take a Mac out**, activate it by hand, and never let it take that release itself.
A release without comin stops comin in the middle of its own activation, and the Mac stays between two systems.

1. If the Mac takes releases, first name it in `observeOnly`, as in step 1 above, merge, and activate it by hand.
2. Delete it from `enrolled` and from that list, and follow `perses-config` again. Merge, and activate it by hand again.

## A server started from an older generation

Someone picked an older entry in the boot menu, or the server restarted before a release had passed its check.
You see `ConvergenceBehind`, because the server does not take the same release twice.

- **To bring it forward now**, [deploy the current release by hand](#deploy-by-hand).
- **To wait**, do nothing. It takes the next release as usual.

If the post says `record: the deploy record is unreadable`, the older system does not know a kind of line that a newer one wrote.
It refuses every release until you deploy to it: run `just host update-ask <server>` with a root key, which also installs its machine key again if its secrets are missing.
