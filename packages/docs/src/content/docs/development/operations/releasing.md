---
title: Releasing to the servers
description: "The operator's runbook for releases: how to release, deploy a release at once, answer each post, take a server or a release back, change keys, and start or stop a server following releases."
---

<!-- not-yet-on: delete this block, down to the closing colons, once requireRelease in modules/lib/fleet-deployer.nix is true -->
:::caution[Not switched on yet]
**The fleet deployer takes any merged commit.** The check that it takes only commits the newest release contains is built and off.
Any commit up to that release will do, also one you did not sign by itself.
A request that names no commit will then deploy the newest release instead of the head of `main`.
:::

A merge changes no server.
You release a merged commit by signing it with a steering key, which lives on a security key, and pyrite, cinnabar and magnetite then take it by themselves, one after another.
You can also deploy a release at once with the [fleet deployer](/development/operations/deploy-delegation/).

**When to release.** Once a week is a good rhythm, and whenever you want a merged change on the servers.
Every morning something waits, the post `ReleaseAwaited` on `fleet-alerts` says how many merges, and since when.

**If you do nothing**, the servers keep what they run, for weeks if need be.
They get no security updates by this way meanwhile, and the next release grows.

**The normal path:**

1. Lock pyrite's screen and leave it on mains power.
2. Plug in one security key and run `just release`.
3. Read the list. Pressing Enter stops here with nothing signed, so this is also how to look at what waits.
4. Type `yes`, enter the key's FIDO2 PIN and touch the key.
5. Nothing more. Within about two hours all three servers run it; the page `fleet-convergence` in Perses shows how far they are, and a server that refuses it posts why.

| You want to | Go to |
|---|---|
| put merged work on the servers | [Release](#release) |
| have it on a server now | [Deploy a release now](#deploy-a-release-now) |
| answer a post | [What each post means](#what-each-post-means) |
| know why a server does not move | [A server that does not take a release](#a-server-that-does-not-take-a-release) |
| undo something | [Take a release back](#take-a-release-back) |
| leave one server alone | [Take one server out](#take-one-server-out) |
| change a key | [Replace a machine key](#replace-a-machine-key), [Change the release keys](#change-the-release-keys) |
| start or stop a server following releases | [Enrol a server](#enrol-a-server) |

## Release

1. Plug in one security key, and only one.
2. In a checkout of the repository, run:

   ```bash
   just release              # the newest merged commit that was built
   just release <commit>     # that commit instead
   just release --all        # to every server at once; also takes a commit
   ```

   Without `--all` the servers take the release one after another, so a fault stops at the first one: use it whenever nothing presses.
   With `--all` every server takes it as soon as it can and none has tried it first: use it for an urgent fix, or for a change the servers must agree on.
   The choice is part of what you sign, so the text above the question says which of the two it is, and changing it means signing again.

3. Read the list. It shows every commit the release adds to the current one, the newest first.
   Updates made by Renovate and the flake updater come last, and only the newest 15 of them are shown.
   If a line starts with `CHANGES KEYS OR WHO MAY RELEASE`, look at the changes to the files it names before you go on.
4. Type `yes`. Anything else stops, with nothing signed.
5. Enter the key's FIDO2 PIN when asked, not its PIV or OpenPGP one, and touch the key when it blinks. The PIN is asked for twice: to read the key, and to sign.

The last line says `is released as … on deploy-signed`.
The build service then checks the signature and moves the branch `deploy`, which the servers read.
It starts on your push and usually needs a minute. If it missed the push, it looks again every hour, on the hour.

A release covers every merge up to its commit. You cannot leave one out of the middle.
You may skip merges at the end by naming an older commit, but never one older than the current release.
If the build service is down, or a commit is still building, that commit is not offered.

To see the current release:

```bash
gh api repos/cameronraysmith/vanixiets/commits/deploy --jq .commit.message
```

The `Main:` line names the released commit.
A second line, `Servers: all at once`, marks a release made with `--all`.

### When each server takes it

This is the order without `--all`.

| Server | Takes the release |
|---|---|
| pyrite | first, on mains power, once its screen is locked or nobody has used it for 30 minutes |
| cinnabar | after pyrite has taken it and passed its check, at the next hourly step |
| magnetite | after cinnabar has taken it and passed its check, at the next hourly step, and once no build is running or waiting |

The hourly step runs at five minutes past the hour, so a server follows the one before it within about an hour.
To go faster, log in to the build service's effects page and click **run** beside `advance-waves` once the server before has taken the release; it is known there within five minutes.
A pyrite that was switched off before the release holds up the others only until it has been silent for 24 hours.
pyrite is alone in the first place, so cinnabar is then the first server to take the release, and nothing has tried it before.
Any other silent server holds them up until you act: start it, deploy the release to it, or take it out of `enrolled`.
The same goes for a pyrite that last reported after the release was signed: it may have hung on it, or merely gone to sleep before its turn.
`ConvergenceBehind` then names the servers that wait, and the last `advance-waves` run on the build service's effects page names the silent one.
A server that rejected a release stops the ones after it.

With `--all` no server waits for another, not even for one that rejected this release or an earlier one.
Each still keeps its own rules: pyrite waits until nobody uses it and it is on mains power, magnetite until no build is running or waiting.
Posts from the other servers may be lost while cinnabar switches, because it runs ntfy.
If the build service has already moved `deploy`, `--all` comes too late for that release: deploy it to the servers that wait, as [below](#deploy-a-release-now).

After it takes a release, a server checks itself for about a minute: no newly failed unit, telemetry running, GitHub and the binary cache reachable.
A unit that failed only for a moment while the release was switched to does not fail the check, if it works again within a minute and a half after that.
It counts as working once it has run for 15 seconds without failing again.
If the check fails, it goes back to the system it ran before.
If it restarts before the check has passed, it also starts the earlier system.
A release that succeeds posts nothing.

A release may leave a server's system as it is.
That server then changes nothing and lets the next one have the release, without a health check of its own.

### What does not wait for a release

Releases are a rule about servers. These still follow every merge to `main`:

- the documentation site;
- the package releases, with their version tags and notes.

No Mac follows releases, so the servers that `just release` names are all the machines that take one.
Deploy the Macs as before, with `just activate` or `just host update-ask <host>`.

### A change two servers must agree on

Servers take a release up to an hour apart, or longer when one is away, so for that time they run different ones.
If two servers must agree on a setting or a shared secret, do one of these:

- Use one release with `--all`. A server that is away, in use or building disagrees with the others until it takes the release.
- Use two releases. The first makes both accept the old and the new value. The second drops the old one, once both run the first.
- Use one release, and deploy it to both at once, as below.

## Deploy a release now

This is the normal way for a server that is awake.
Ask an agent session whose worker may request deploys to run, for each server:

```bash
fleet-deploy <server> <commit> --session <id>
```

`<commit>` is the one on the `Main:` line.
The session gets the log and one result; [Deploy delegation](/development/operations/deploy-delegation/) lists them.

- The server gets the release without waiting for the others to take it first. The deploy still checks its health afterwards.
- The server is held for 24 hours, so it takes no other release until then. End the hold with the same session once it is done:

  ```bash
  ssh fleet-deployer release <server> --session <id>
  ```

- Servers later in the order wait until the hold has ended.
- Deploy magnetite when no build runs. The deploy can restart the build service.

## What each post means

These come on the ntfy topic `fleet-converge`:

| Post | Meaning | Do |
|---|---|---|
| `<server> rejected main …` (high) | The release failed its check there. The server is back on its earlier system and never takes that commit again. | Read the reason in the post. Merge a fix or a revert, and release it. If the reason says `switch inhibitor`, see [A release that needs a restart](#a-release-that-needs-a-restart). |
| `<server> refuses main …` | The server has turned the release down for over an hour. It is not broken. | Find the word after the time in [the table below](#a-server-that-does-not-take-a-release). |
| `<server> does not start from main …` (high) | The release runs and is healthy, but a restart may bring back the earlier system. | Nothing at first: it tries again every 5 minutes. If it goes on, read the reason in the post. Avoid restarting it until then. |
| `ConvergenceHeldOrWaiting` (daily, 09:00 New York) | The servers that take no release now, with the reason for each. | Nothing for a hold you want. For the others, see the table below. |

These come with the other fleet alerts, on the topic `fleet-alerts`:

| Post | Meaning | Do |
|---|---|---|
| `ReleaseAwaited` (daily, 09:00 New York) | Merges wait for you to release them. | `just release`, or nothing if you wait on purpose. |
| `ConvergenceBehind` | The server should have the release by now and does not. Nothing holds it. | On the server, run `sudo comin status` and read the end of `/var/log/fleet-converge-gate.log`. If several servers are behind, look first at the last `advance-waves` run on the build service's effects page. Deploying the release brings the server up to date meanwhile. |
| `ConvergenceWaitingForKey` | The release names a machine key the server does not have. | See [`machine-key`](#a-server-that-does-not-take-a-release) below. |
| `DeployHeadUnverified` | The newest commit on `deploy` is not a release you signed. The servers refuse it. | Release nothing until you know where it came from. Look at the branch's commits on GitHub and the last `advance-deploy` runs. If you have just begun to sign with a new key, deploy magnetite, and the alert ends. |

Every request to the fleet deployer also posts its result to `fleet-deploy`.

## A server that does not take a release

The word stands in the post, and in `/var/log/fleet-converge-gate.log` on the server after `refused:`.

| Word | What it waits for | Do |
|---|---|---|
| `hold` | The end of a hold. The post names who set it and until when. | Wait, or [end the hold](#end-a-hold). |
| `needs-push` | One deploy. The server has no record of which commit it runs, for example after a reinstall. | Deploy the release with the fleet deployer, or run `just host update-ask <server>`. Once is enough. |
| `machine-key` | Its key. The release names a machine key the server does not have. | If you replaced the key, run `just host update-ask <server>` with a root key plugged in. If nobody did, find out who changed `sops/machines/<server>/key.json` before anything else. The fleet deployer refuses such a commit too, so it cannot help here. |
| `machine-key-unknown` | A key that can be compared. Either the server's own key file or the release's `key.json` cannot be read. It does not pass by itself. | See [below](#machine-key-unknown). |
| `rejected` | A newer release. This one failed here before. | Merge a fix or a revert, and release it. |
| `backward` | A release that contains what it runs. The server runs a newer commit than the release, usually after a hand deploy. | Release that commit or a newer one. |
| `watcher`, `activating`, `deploying` | The end of a deploy that is under way. | Wait. A watcher ends by itself; the post says how to end one that does not. |
| `nixbot-busy`, `nixbot-unknown` | A quiet build service (magnetite only). | Wait. For `nixbot-unknown`, check that the build service runs. |
| `laptop-active`, `laptop-battery` | A locked screen or 30 idle minutes, on mains power (pyrite only). | Lock pyrite's screen and leave it plugged in, or deploy the release. |
| `record` | A deploy record it can read. | See [A server started from an older generation](#a-server-started-from-an-older-generation). |
| `observe-only` | Nothing. It only watches releases for now. | See [Enrol a server](#enrol-a-server). |

### No word, only `ConvergenceBehind`

`ConvergenceBehind` names the server, and the log on it has no `refused:` for the release. Two things look like this:

- **The server could not evaluate the release.** `sudo comin status` shows the error. The server does not try the same release again by itself.
- **The log says `comin does not deploy`.** Someone deployed something else to the server since it last took a release, and the new release has the same system as that earlier one.

In both cases, deploy the release with the fleet deployer, or release something newer that changes the server.

### `machine-key-unknown`

No alert carries this name. You learn of it from the `refuses main` post, after an hour.

1. On the server, as root, run `age-keygen -y /var/lib/sops-nix/key.txt >/dev/null`. It prints nothing when the key file is good.
2. If it fails, install the key again with `just host update-ask <server>` and a root key.
3. If it is good, look at `sops/machines/<server>/key.json` on `main`. When someone deleted or broke it, restore it, merge and release.

### End a hold

First choice: the session that set it runs `ssh fleet-deployer release <server> --session <id>`.

To end every hold on a server yourself, plug in one security key and run this in a shell that has the `ssh-sk` package:

```bash
d=$(mktemp -d)
(cd "$d" && ssh-keygen-sk -K)
ssh-sk -i "$d"/id_ed25519_sk_rk_vanixiets-steering -o IdentitiesOnly=yes \
  fleet-deployer@cinnabar.vanixiets.internal release <server>
rm -r "$d"
```

It asks for the PIN and a touch.
The hold of a hand deploy still running is left alone. It ends with that deploy, or after 2 hours.

## Take a release back

**On every server.** Revert the change in a pull request, merge it and release it.
A release only goes forward, so the revert is a new release.
This is the same for a release that failed and for one that works but that you no longer want.

**On one server, now.** Deploy an older released commit to it:

```bash
fleet-deploy <server> <older commit> --hold 72 --session <id>
```

It stays there while the hold lasts, 72 hours at most.
Release the revert before then: once the hold has ended, the server follows releases again.

**On the server itself.** As root:

```bash
nixos-rebuild switch --rollback
```

This goes back one release. It sets no hold, so the next release replaces it.
The server does not take the same release twice, so `ConvergenceBehind` may fire until you release something newer.

An older generation opens its secrets with the machine key of its time.
A server's key file keeps the current key and the one before it.
Once a key is no longer in that file, generations from its time start without their secrets, so go back by a release instead.

## A change to the health check

A server judges a release with the health check it already runs, and keeps using it until comin restarts.
A release, a deploy with the fleet deployer and a deploy by hand each restart comin by themselves, once the switch is over.
So a repair of the health check cannot arrive by a release that the faulty check would reject:

1. Merge it, and deploy it to pyrite alone.
2. If the change touches what the check asks an outside address, try that request from pyrite. No test in the repository asks the real addresses.
3. Do the same on cinnabar, then on magnetite, and release that commit or a newer one.

The check asks the binary cache under its own name, `fleet-converge-health`. That it gets an answer does not show that Nix, which asks under another name, gets one.

## Take one server out

**For up to three days**, hold it at what you want it to run:

```bash
fleet-deploy <server> <commit> --hold 72 --session <id>
```

Servers later in the order wait for it, for the length of the hold.

**For longer**, undo its enrolment as described in [Enrol a server](#enrol-a-server).
The other servers then no longer wait for it.
pyrite is the exception: it goes first, and the checks fail a change that takes it out while cinnabar or magnetite still follows.
A pyrite that you switched off before a release needs nothing: the others go on once it has been silent for 24 hours.

## A release that needs a restart

Some parts of a system, D-Bus for example, cannot be replaced while it runs.
A server rejects a release that changes one. The post says `switch inhibitor`, and gives the exact command for that server.

1. On the server, as root, run the command from the post. It makes the release the system the server starts from.
2. Restart the server.
3. Merge and release something newer. The server takes it, and the next server gets its turn.
4. The next server rejects the release for the same reason, with its own post. Repeat from step 1.

The fleet deployer cannot do this either: the server has to restart.

## Deploy by hand

Use this when the fleet deployer cannot do it: to install a machine key, or when cinnabar is down.

1. Plug in a root key.
2. Run `just host update-ask <server>`.
3. Read the difference it prints, and answer `y`. Anything else changes nothing.
4. Give the PIN and one touch. If it asks for a second touch, stop with Ctrl-C.

It always deploys the newest `main`, released or not. It cannot go back to an older commit.
If that commit is not released yet, the server refuses releases with `backward` until you release that commit or a newer one.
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

Do not run `just host update-ask` on that server between steps 1 and 2: it installs the key `main` holds, which is still the old one.

## Change the release keys

The keys that may sign a release are `steeringKeys` in `modules/home/users/crs58/meta.nix`, and nowhere else.
A server accepts the keys of the release it runs now, so one rule covers every change:

**Sign with a key that was in the list before and stays in it, until pyrite, cinnabar and magnetite all run the release with the change.**

**Add a key.** With only the new security key plugged in:

```bash
ssh-keygen-sk -t ed25519-sk -O resident -O verify-required -O application=ssh:vanixiets-steering
```

Add the line from the `.pub` file to the list, merge, and release with an old key.

**Remove a key.** Delete its line, merge, and release with a key that stays.

**One security key is lost.** Remove its key as above, signing with the other one. Then add a new one.

**Both are lost.** Make a new key, put it in the list in place of the old ones and merge.
Then run `just host update-ask` for pyrite, cinnabar and magnetite with a root key. From then on the new key releases.

A release signed with a key a server does not know yet is refused there and does no harm. The next one signed with a known key brings the server on.

## Enrol a server

pyrite, cinnabar and magnetite follow releases.
These steps bring back a server that was taken out.

1. **Add it.** Put the server in `enrolled` in `modules/lib/fleet-convergence.nix`.
   The same change edits the servers' list in `modules/nixos/perses/resources/dashboard-fleet-convergence.json`; the check `perses-config` prints what to put there.
   For magnetite, it also adds `comin.service` to `memoryBudgetUnits` in `modules/clan/services/otel-collector/schema.nix`.
2. **Deploy it.** Merge, release, and deploy the release to the server with the fleet deployer. End the hold of that deploy.
3. **Check.** The server takes the newest release by itself, also when it runs it already. `/var/log/deploy-record.jsonl` on the server then gets a line with `"kind":"converged"`.

To let a server only watch at first, give `observeOnly` its name too: `lib.subtractLists enrolled hosts ++ [ "<server>" ]`.
It then fetches and builds each release and changes nothing, and `/var/log/fleet-converge-gate.log` says `refused: observe-only`.

**To take a server out**, take it out of `enrolled`, with the same edits undone.
Merge, release, and deploy the release to it with the fleet deployer. Until that deploy it goes on following releases.
To stop every server at once, release nothing.

## A server started from an older generation

Someone picked an older entry in the boot menu, or the server restarted before a release had passed its check.
You see `ConvergenceBehind`, because the server does not take the same release twice.

- **To bring it forward now**, deploy the current release with the fleet deployer.
- **To wait**, do nothing. It takes the next release as usual.

If the post says `record: the deploy record is unreadable`, the older system does not know a kind of line that a newer one wrote.
It refuses every release until you deploy to it. Do that with the fleet deployer.
If its secrets are missing as well, use `just host update-ask <server>` with a root key.
