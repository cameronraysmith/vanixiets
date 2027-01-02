# Release to the servers

A merge changes no computer.
You release merged changes by signing a commit with a release key, which lives on a security key.
The servers pyrite, cinnabar and magnetite and the Macs argentum, rosegold and stibnite then take the release by themselves.

Release about once a week, and whenever you want a merged change on the servers.
If you do nothing, they keep what they run, also for weeks, but they get no security updates this way, and the next release grows.

| You want to | Go to |
|---|---|
| put merged work on the servers | [Release](#release) |
| have it on a server now | [Deploy by hand](#deploy-by-hand) |
| answer a post | [What each alert means](#what-each-alert-means) |
| know why a server does not move | [A server that does not take a release](#a-server-that-does-not-take-a-release) |
| undo something | [Roll back a release](#roll-back-a-release) |
| leave one server alone for a while | [Exclude a server from releases](#exclude-a-server-from-releases) |
| change a key | [Replace a machine key](#replace-a-machine-key), [Change the release keys](#change-the-release-keys) |
| start or stop following releases | [Enroll a server](#enroll-a-server), [Enroll a Mac](#enroll-a-mac) |

## Release

1. Lock pyrite's screen and leave it on mains power.
2. Plug in one security key, and only one.
3. In the folder that has `flake.nix`, run:

   ```bash
   just release              # the newest merged commit that was built
   just release <commit>     # that commit instead
   ```

4. Read the list. Its first line names the release's number and its commit, and below stands every commit that the release adds, the newest first.
   The updates that robots made come last, and only the newest 15 of them are shown.
   If a line speaks of keys, signers and hosts, read [Lines about keys and signers](#lines-about-keys-and-signers) before you go on.
5. Type `yes`. Anything else stops, with nothing signed, so this is also how to look at what waits.
6. Enter the key's FIDO2 PIN, not its PIV or OpenPGP one, and touch the key when it blinks. The PIN is asked for twice: to read the key, and to sign.

The last line says `release … is on deploy`, the branch that the computers read.
Merge nothing from then on until magnetite runs the release, because magnetite waits while a merge is being published.
The page "Host deployments" in the dashboards shows which computer runs what, and one that refuses the release posts why.

A release covers every merge up to its commit, so you cannot leave one out of the middle.
You may name an older commit to skip the newest merges, but never one older than the current release.

### Lines about keys and signers

`just release` compares the keys, signers and hosts of the new commit with those of the current release.
It prints nothing about them when they are equal and no file that holds them has changed.

| Line | What to do |
|---|---|
| `CHANGES KEYS OR WHO MAY RELEASE: <names>` | Find the commit that made each change, and release only if you know why it was made. Any change under `sops/` and `vars/` counts, because those files are encrypted and cannot be compared by meaning. |
| `<files> changed; the keys, signers and hosts are the same, the rest of the change is for review` | Read the changes to these files as you would any other. |
| `CHANGES KEYS OR WHO MAY RELEASE: could not be compared (<reason>)` | Remove the cause and run the command again, or read the changes yourself. If the new commit itself has an error, do not release it: the servers could not evaluate it either. |

This shows the changes, in a clone of `sciexp/vanixiets` with the two commits that the list names:

```bash
git diff <current release's commit> <new commit> -- sops vars modules/lib/fleet-convergence.nix modules/system/fleet-convergence.nix 'modules/home/users/*/meta.nix'
```

`modules/system/fleet-convergence.nix` also decides what a server accepts. A change to it alone prints the second line, which does not say what the servers will accept.

### When each computer takes a release

| Computer | Takes the release |
|---|---|
| cinnabar | as soon as it sees it |
| magnetite | once nixbot has no step running or waiting, such as a publication after a merge. If the release restarts something that builds need, it also waits for running builds, ten minutes at most |
| pyrite | on mains power, once its screen is locked or nobody has used it for 30 minutes |
| argentum, rosegold | on mains power, also while somebody uses it |
| stibnite | the same, once crs58 is logged in at the desktop |

None waits for another.
Posts from the others may be lost while cinnabar switches, because cinnabar sends them.

After the switch, a computer checks itself for about a minute: no newly failed unit, telemetry running, GitHub and the binary cache reachable.
If the check fails, or the computer restarts before it has passed, it goes back to the system that it ran before.
A release that succeeds posts nothing.

For some minutes the computers run different releases, and longer when one is away.
If two must agree on a new value, use two releases: the first makes both accept the old and the new one, and the second drops the old one.

## What each alert means

These posts come on the topic `fleet-alerts`:

| Post | Meaning | Do |
|---|---|---|
| `<server> rejected main …` | The release failed its check there. The server is back on its earlier system and never takes that commit again. | Read the reason in the post. Merge a repair or a revert, and release it. For `switch inhibitor`, see [A release that needs a restart](#a-release-that-needs-a-restart). |
| `<server> FAILED to roll back main …` | The release failed, and the server is not back on its earlier system, or only in part. | If the post says that a restart boots the earlier system, restart the server. Otherwise [deploy to it by hand](#deploy-by-hand). |
| `<Mac> has not finished activating main …` | The Mac began two hours ago and has not ended, usually because an installer that Homebrew started hangs. | On the Mac, end that installer, and then activate the Mac by hand, as in [Enroll a Mac](#enroll-a-mac). |
| `<server> refuses to deploy main …` | The server has turned the release down for over an hour. With the word `other-files` it comes at once. | Find the word in [the table below](#a-server-that-does-not-take-a-release). |
| `<server> could not set main … as the boot default` | The release runs, but a restart may bring back the earlier system. | Do not restart it. It tries again every 5 minutes; if that goes on, read the reason in the post. |
| `ReleaseAwaited`, each morning | Merges wait for you. | `just release`, or nothing if you wait on purpose. |
| `ConvergenceHeldOrWaiting`, each morning | The servers that take no release now, with the reason. | Nothing for a hold that you want. For the others, see the table below. |
| `ConvergenceBehind` | A server has not taken the release after 4 hours, or pyrite or a Mac after 24 hours switched on. | See whether it still waits for [its own conditions](#when-each-computer-takes-a-release). If not, read the end of `/var/log/fleet-converge-gate.log` there. |
| `ConvergenceWaitingForKey` | The release names a machine key that the server does not have. | See `machine-key` in the table below. |
| `HandDeployUnfinished` | A deploy by hand has not reported its end for over 3 hours, and keeps releases away until then. | See [A deploy by hand that never ended](#a-deploy-by-hand-that-never-ended). |
| `DeployHeadUnverified` | The newest commit on `deploy` is not a release that you signed. No server runs it. | See [A commit on `deploy` that is not yours](#a-commit-on-deploy-that-is-not-yours). |

### A commit on `deploy` that is not yours

There is nothing to do at once.
Your next `just release` lists such commits, goes on top of them and carries nothing of their files, and the alert ends.
Without anything new to release, it signs the current commit again.

If the alert comes back, something keeps writing to the branch.
Only your sign-in at GitHub and our GitHub App can do that, so look at the branch's commits and at your security log there.
Never move `deploy` back to be rid of the commit: the servers would refuse the branch until comin, the program that fetches releases, is started again on each.

If `just release` says that it sees no release signed by a listed key, that is right only directly after you replaced a release key.
Otherwise answer `no` and find out why.

## A server that does not take a release

The word stands in the post, and after `refused:` in `/var/log/fleet-converge-gate.log` on the server:

| Word | It waits for | Do |
|---|---|---|
| `hold` | the end of a hold. The post names who set it and until when | wait, or [end the hold](#end-a-hold) |
| `needs-push` | one deploy by hand, for example after a new installation | `just host update-ask <server>`, once |
| `machine-key` | its key. The release names one that it does not have | If you replaced the key, run `just host update-ask <server>`. If nobody did, first find out who changed `sops/machines/<server>/key.json`. |
| `machine-key-unknown` | a key that can be read | see [below](#machine-key-unknown) |
| `off-main`, `unproposed` | the commit on `main`, or on `deploy-proposed`, where built commits stand | Wait 10 minutes. If it goes on, find out how that release was made, and release a proposed commit. |
| `unproven` | those branches, which it cannot read | look at `sudo comin status` there |
| `other-files` | a newer release, because this one does not hold the files of the commit that it names | Release nothing until you know how it was made. Then release the commit again. |
| `trailer` | a release that names its commit, which one made by hand may not do | release the commit with `just release` |
| `rejected` | a newer release, because this one failed there | merge a repair, and release it |
| `backward` | a release that contains what it runs, usually after a deploy by hand | release that commit or a newer one |
| `watcher`, `activating`, `deploying` | the end of a deploy that is under way | wait |
| `no-watcher` | the program that would bring it back, which did not start | Read `journalctl -u fleet-converge-gate` there, or on a Mac the lines before this one in the log. |
| `nixbot-step`, `nixbot-busy` | the end of a step or of builds at nixbot (magnetite only) | Wait. If a step hangs, stop it on nixbot's page. |
| `nixbot-unknown` | an answer from nixbot, or of what the release would restart (magnetite only) | see whether nixbot runs; if the text names `dry-activate`, run that command as root |
| `laptop-active`, `laptop-battery` | a locked or unused screen, or mains power | lock pyrite's screen, or plug the computer in |
| `no-session` | a login at the Mac's desktop | the person whom the log names logs in there |
| `record` | a deploy record that it can read | see [A server started from an older generation](#a-server-started-from-an-older-generation) |
| `observe-only` | nothing: it only watches releases | see [Enroll a server](#enroll-a-server) or [Enroll a Mac](#enroll-a-mac) |

If the log has no `refused:` for the release, the server could not evaluate it, which `sudo comin status` shows, or somebody has deployed something else there.
In both cases [deploy the release by hand](#deploy-by-hand), or release something newer.

### `machine-key-unknown`

1. On the server, as root, run `age-keygen -y /var/lib/sops-nix/key.txt >/dev/null`. It prints nothing when the key file is good.
2. If it fails, install the key again with `just host update-ask <server>`.
3. If it is good, look at `sops/machines/<server>/key.json` on `main`. If somebody broke or deleted it, restore it, merge and release.

### End a hold

As root on the server, read which hold is active:

```bash
grep '"kind":"hold"' /var/log/deploy-record.jsonl | tail -n 1
```

It has ended if its `until` is past, or if a later line has `"kind":"release"` and its id.
Otherwise end it, with its `hold` in the place of `<id>`:

```bash
deploy-record-append '{"host":"<server>","kind":"release","release":"<id>","by":"root on <server>"}'
```

Leave the hold of a deploy that still runs, or the next release switches the server at the same time.
The hold of [`just host repair`](../when-something-is-down/repair-one-machine.md#repair-a-server-from-a-clone-on-your-disk) lasts 72 hours.
End it once a release contains the repair; earlier, the next release brings the fault back.

#### A deploy by hand that never ended

`HandDeployUnfinished` names the server, the hold and the person.
Ask that person whether the run still goes on in the terminal where it was started.
Only once you know that it has ended, run the command in the post, as root on the server.
If the post gives no command because of an unusual id or name, first find out who wrote that line in `/var/log/deploy-record.jsonl`.

## Roll back a release

**On every server.** Revert the change in a pull request, merge it and release it.
A release only goes forward, so the revert is a new release.

**On one server, now.** Put an older released commit on it, from a clone that has it:

```bash
just host repair <server> <older commit>
```

It stays there for 72 hours. Release the revert before then.

**On the server itself**, as root:

```bash
nixos-rebuild switch --rollback
```

This goes back one release, and the next release replaces it unless you [set a hold first](../when-something-is-down/first-steps.md#then-go-back).

An older system opens its secrets with the machine key of its time.
A server's key file holds its present key and the one before it, so go back no further than that, except by a release.

## Deploy by hand

This gives a server the newest signed release at once, or installs its machine key:

1. Plug in a root key.
2. In the folder that has `flake.nix`, run `just host update-ask <server>`.
3. Read the difference that it prints, and answer `y`. Anything else changes nothing.
4. Give the PIN and one touch. If it asks for a second touch, stop with Ctrl-C.

> [!IMPORTANT]
> **In a clone that has `flake.nix` at its top, this command refuses to start.**
> It runs a program from `main` while a root key is at hand, and here [no check looks at who signed a commit](how-a-change-is-checked-and-merged.md#merging-a-pull-request).
> It starts only where vanixiets is a folder of a larger repository, whose checks do that.

It deploys no older release and no commit that is not released, and stops if the newest commit on `deploy` is not signed by a release key.
For any other commit, use [`just host repair`](../when-something-is-down/first-steps.md#deploy-by-hand).

## Exclude a server from releases

For up to three days, hold it at what you want it to run, with `just host repair <server> <commit>`.
For longer, take it out as described in [Enroll a server](#enroll-a-server).

## A release that needs a restart

Some parts of a system, such as D-Bus, cannot be replaced while it runs.
A server rejects a release that changes one, and the post says `switch inhibitor` and gives the command for that server.

1. On the server, as root, run the command from the post. The server then starts from the release.
2. Restart the server.
3. Repeat this on each server that posts the same.

Set a hold first if you want to restart later.
Without one, `RestartChangesSystem` is posted after 20 minutes, and its advice not to restart is wrong in this case.

## A change to the health check

A server judges a release with the health check that it already runs.
So a repair of the check cannot arrive by a release that the faulty check would reject.
Merge it, put it on pyrite with `just host repair pyrite <commit>`, then on cinnabar, and on magnetite last.
Release that commit or a newer one, and [end the three holds](#end-a-hold).

## Replace a machine key

A machine key is what a server opens its secrets with.
`pkgs/by-name/reader-reencryption/README.md` has the procedure, under "Replacing one running machine's key": a command makes the new key, encrypts the secrets anew and installs the key on the server, and then you merge and release.
Do not run `just host update-ask` on that server in between, because it installs the key that the release holds, which is still the old one.

## Change the release keys

The keys that may sign a release are `steeringKeys` in `modules/home/users/crs58/meta.nix`, and nowhere else.
A server accepts the keys of the release that it runs, so one rule covers every change:

**Sign with a key that was in the list before and stays in it, until every computer runs the release with the change.**

- **Add a key.** With only the new security key plugged in, run the command below. Add the line from the `.pub` file to the list, merge, and release with an old key.

  ```bash
  ssh-keygen-sk -t ed25519-sk -O resident -O verify-required -O application=ssh:vanixiets-steering
  ```

- **Remove a key, or replace a lost one.** Delete its line, merge, and release with the key that stays. Then add a new one.
- **Both are lost.** Put a new key in the place of the old ones, merge, and release that commit with the new key. The servers refuse it, because they do not know the key. Then fetch, and run `just host update-ask` for pyrite, cinnabar and magnetite with a root key.

## Enroll a server

These steps bring back a server that was taken out:

1. Put it in `enrolled` in `modules/lib/fleet-convergence.nix`. The check `perses-config` prints what to change in the dashboard's file `modules/nixos/perses/resources/dashboard-host-deployments.json`. For magnetite, also add `comin.service` to `memoryBudgetUnits` in `modules/clan/services/otel-collector/schema.nix`.
2. Merge, release, and [deploy the release by hand](#deploy-by-hand).
3. Check that `/var/log/deploy-record.jsonl` on the server gets a line with `"kind":"converged"`.

To let a server only watch at first, name it in `observeOnly` too: `lib.subtractLists enrolled hosts ++ [ "<server>" ]`.
It then fetches and builds each release and changes nothing.

**To take a server out**, undo the same edits, merge, release, and deploy the release by hand.
Until that deploy it goes on following releases.

## Enroll a Mac

"Activate it by hand" means here:

- stibnite: [update it](../set-up/set-up-a-new-mac.md#update-the-mac) on the Mac itself, as soon as the change is merged;
- argentum and rosegold: release the change, then [deploy it by hand](#deploy-by-hand) with a root key plugged in.

1. **Let it watch.** In `modules/lib/fleet-convergence.nix`, name the Mac in `enrolled` and in `observeOnly`, and follow the check `perses-config` as for a server. Merge, and activate the Mac by hand.
2. After a release, `/var/log/fleet-converge-gate.log` on it says `refused: observe-only`.
3. **Let it take releases.** Delete the Mac from the list in `observeOnly`, and follow `perses-config` again. Merge, and activate it by hand.
4. After the next release, `/var/log/deploy-record.jsonl` on it gets a line with `"kind":"converged"`.

Know this about a Mac that takes releases:

- **Sleep.** It takes the newest release after it wakes, and skips those in between. On battery it takes none.
- **Homebrew.** Every release installs the listed apps that are missing and removes those that are not listed. When Homebrew fails, the Mac goes back to its earlier system.
- **`/etc/pam.d`.** macOS refuses comin a new file there, so the Mac rejects such a release and every later one. Activate it by hand once.
- **Your own changes.** `just activate` with files that are not merged keeps releases away for 24 hours, or until you [update the Mac](../set-up/set-up-a-new-mac.md#update-the-mac).
- **If comin is gone**, `sudo launchctl print system/com.github.nlewo.comin` finds no service. This loads it again:

  ```bash
  sudo launchctl bootstrap system /Library/LaunchDaemons/com.github.nlewo.comin.plist
  ```

**To take a Mac out**, never let it take that release itself, because comin would be stopped in the middle of its own activation.
First name the Mac in `observeOnly`, merge, and activate it by hand.
Then delete it from `enrolled` and from that list, follow `perses-config`, merge, and activate it by hand again.

## A server started from an older generation

Somebody picked an older entry in the boot menu, or the server restarted before a release had passed its check.
You see `ConvergenceBehind`, because the server does not take the same release twice.
It takes the next release as usual; to bring it forward now, [deploy the current one by hand](#deploy-by-hand).

If the post says `record: the deploy record is unreadable`, the older system does not know a kind of line that a newer one wrote.
It refuses every release until you run `just host update-ask <server>` with a root key.
