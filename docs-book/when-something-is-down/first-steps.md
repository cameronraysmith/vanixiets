# First steps

Find what you see in the table, and go to its section.
Each section says what its steps depend on, because the usual tools may be down as well.

**This website runs on magnetite, in our private network, and may be down with them.**
Its pages are also in a clone that you already have, in `docs-book/`, and [on GitHub](https://github.com/sciexp/vanixiets/blob/main/docs-book/when-something-is-down/first-steps.md).
For the case that you reach none of these, keep [this one file](https://docs.vanixiets.sciexp.internal/without-a-network.html) on your phone and on your Mac.
It has this section, and the pages on releases, accounts and keys, and opens without a network.

- **On the phone,** open the file and choose "Download" or "Save to Files" in the browser.
- **On a Mac,** run this, and again each month:

  ```bash
  curl -fo ~/Documents/without-a-network.html https://docs.vanixiets.sciexp.internal/without-a-network.html
  ```

1. See how far it reaches: one site, one person, one server or everything. Try a second device on another network.
2. Look at the topic `fleet-alerts`, and for an email from healthchecks.io.
3. Is something deleted or damaged? [Secure the good copy](#first-secure-the-good-copy) before anything else.
4. If it began with a release or a change, go back first, and look for the cause afterwards.
5. Otherwise get a shell on the server by the first way that works.

| What you see | Begin at |
|---|---|
| A name ending in `.sciexp.internal` does not open, and public sites do | [Reach a server](#reach-a-server) |
| The websites fail, and so does SSH to magnetite | [Reach a server](#reach-a-server), from its second way on |
| A server answers on none of these ways | [The server does not start](#the-server-does-not-start) |
| A post with `[FIRING]` or `FAILED` | [What an alert means](#what-an-alert-means) |
| An email from healthchecks.io, or no posts where there should be some | [The alerts are silent](#the-alerts-are-silent) |
| Trouble since a release or an activation | [Go back to the release before](#go-back-to-the-release-before) |
| Nobody can sign in | [Nobody can sign in](#nobody-can-sign-in) |
| One person cannot sign in | [One person cannot sign in](#one-person-cannot-sign-in) |
| A computer of ours is lost or stolen | [A computer is lost or stolen](a-computer-is-lost-or-stolen.md), at once |
| Data is missing or damaged, or a disk is lost | [Restore data](#restore-data) |
| A backup, or a key that opens one, has come into the wrong hands | [If a backup leaks](backups-and-restoring.md#if-a-backup-leaks) |

If nothing is down and you read this in calm, prepare with [Before anything happens](#before-anything-happens).

Two rented servers carry almost everything, and [What runs where](../computers/what-runs-where.md) has the full list:

| Server | While it is down, these are missing |
|---|---|
| magnetite | the websites, both sign-in servers, the build service and merge queue, the dashboards, and the program that judges alerts |
| cinnabar | the alerts on phones, and new connections to the tailnet, the second network beside the private one |

**If your login key is not on the servers**, you cannot do the steps on a server.
Tell an administrator the address or program, the exact message, when it began, and whether a second device shows the same.
On your own Mac you can [undo the last activation](#a-mac) yourself if you know an administrator password for it.

## Reach a server

You see that `ssh <hostname>.sciexp.internal` does not answer.
Try these in order; each needs your login key, and each depends on less of our own network than the one before:

| Way | Command | Depends on |
|---|---|---|
| Private network | `ssh <hostname>.sciexp.internal` | the private network |
| Tailnet: cinnabar, magnetite, pyrite | `ssh <hostname>.sciexp-tailnet.internal` | your Mac's membership; for a new path also cinnabar |
| Public address: cinnabar, magnetite | `ssh -o HostName=<address> <hostname>.sciexp.internal` | the server itself |
| Provider's console | in the browser, at Hetzner | your login there |

These commands rest on the SSH settings that a managed Mac has.
Keep the server's name in the command, as the third line does, and never type the bare address alone.
SSH then compares the server's key with the one it knows under that name.
If it warns that the key has changed, stop: you may be talking to another machine.

pyrite is a laptop and has no public address.
[In its home network](repair-one-machine.md#pyrite-in-the-home-network) it is reached at the address the router gave it, and from elsewhere [over iroh](repair-one-machine.md#pyrite-over-iroh).
The Macs refuse connections from the tailnet, so [the person at the machine](repair-one-machine.md#macs-the-person-at-the-machine) helps there.

Once you are on the server, look at these first.
A full disk or memory stops many services at once:

```bash
systemctl --failed
df -h /
free -h
sudo journalctl -b -p err -n 50 --no-pager
```

### The private network is down

You see that public sites open and that no name ending in `.sciexp.internal` answers.
On a Mac or a server, this lists the members it reaches:

```bash
sudo tinc -n vanixiets dump reachable nodes
```

If only your Mac reaches nobody, the fault is on your side: try another network first.
If a server is missing for everybody, log in to it by its public address and look at the service:

```bash
systemctl status tincr-vanixiets
sudo journalctl -u tincr-vanixiets -n 50 --no-pager
sudo systemctl restart tincr-vanixiets
```

The restart ends every connection through the private network, so do not run it from a session that uses it.

### Only the names fail

You see that `ssh <hostname>.sciexp.internal` works from a Mac while the same name does not open on a phone.
Servers and managed Macs carry the names in a file of their own, and SSH carries the address too.
Phones ask the name servers on cinnabar and magnetite instead.
Log in to both and look at `systemctl status dnsmasq`.

### The server does not start

You see that not even the public address answers.
This takes a login at Hetzner, and our own network plays no part.
Without that login you cannot go on: ask an administrator who has one.

Open the server's console there, and look at what it shows:

| The console shows | Do this |
|---|---|
| a normal login | The server runs, and its network is at fault. Log in as `cameron`, with the first password below. |
| nothing, or it hangs | Restart the server there, and watch it start. |
| the emergency shell, which asks for a password | Type the second password below, and go on [as below](#in-the-emergency-shell). |

Choose an earlier entry in the boot menu only if the trouble began with a release, and [read this first](#go-back-to-the-release-before).

Both passwords are in the repository, encrypted for the root keys and the recovery key.
With a root key plugged in, these print them; run them in a terminal of your own, never in the window of an agent:

```bash
with-root-key --alone sops decrypt vars/shared/user-password-cameron/user-password/secret
with-root-key --alone sops decrypt vars/per-machine/<hostname>/emergency-access/password/secret
```

The first opens the account at the console, and never over SSH.
After that login, `ip -brief address` shows whether the server has its public address, and `systemctl status systemd-networkd` why not.

#### In the emergency shell

The second password opens only this shell, which appears when the start fails before the disk is in use.
These only read:

```bash
systemctl --failed
journalctl -b -p err -n 50 --no-pager
zpool status
zpool import
```

- `zpool import` names the disk's pool when it was found and not opened. It imports nothing in this form.
- If one of them shows the pool as `ONLINE`, restart with `systemctl reboot`.
- If neither shows it, or the state is another, do not repair it. Ask Hetzner about the disk.
- A lost disk means a new installation: [Restoring everything onto a rebuilt host](backups-and-restoring.md#restoring-everything-onto-a-rebuilt-host).

**Before you restart pyrite**, make sure that somebody is beside it: its disk is encrypted and has to be unlocked there at every start.

## What an alert means

| The post looks like this | Explained in |
|---|---|
| `[FIRING] <alert> <hostname>` | [Reading alerts](alerts.md#reading-alerts), one line for each alert |
| `FAILED <unit> on <hostname>` | [Reading failure notices](alerts.md#reading-failure-notices) |
| a server `rejected`, `refuses` or `FAILED to roll back` a release | [What each alert means](../configuration/release-to-the-servers.md#what-each-alert-means) |
| `PostgresqlBackupStale` | [When PostgresqlBackupStale fires](backups-and-restoring.md#when-postgresqlbackupstale-fires) |
| `OmnigraphNotServing`, `OmnigraphBackupStale` | [OmniGraph](../computers/omnigraph.md#when-omnigraphnotserving-fires) |

`[RESOLVED]` or `RESOLVED` says that the fault has ended.

### The alerts are silent

magnetite judges the alerts, and cinnabar sends them.
So their silence does not show that all is well:

| You have | Then |
|---|---|
| `[FIRING] AlertEvaluatorSilent magnetite` | magnetite or its way to cinnabar is down, and nothing judges alerts |
| an email from healthchecks.io and no post | cinnabar, or the ntfy service on it, is down: [look there](#make-the-alerts-arrive-again) |
| `FAILED fleet-deadman.service on cinnabar` beside the email | the alerts work; cinnabar could not report to healthchecks.io |

healthchecks.io is outside our network and writes to a mailbox that our servers do not host.
[Which watch sees that a site is away](alerts.md#which-watch-sees-that-a-site-is-away) lists which faults show where, and which show nowhere.

On magnetite itself, without cinnabar, this lists what fires now:

```bash
sudo jq -c '.instances[] | select(.phase == "firing") | {alert, labels}' /var/lib/fleet-alert/state.json
```

### Make the alerts arrive again

**First rule out the phone.**
On a Mac in the private network, open `https://ntfy.sciexp.internal/fleet-alerts`.
If new posts stand there, the server works.
Then the phone is muted, has lost the subscription, or is not in the private network: [Subscribing to fleet-alerts](alerts.md#subscribing-to-fleet-alerts).

If the page does not open, [log in to cinnabar](#reach-a-server) and look:

```bash
systemctl status tincr-vanixiets caddy ntfy-sh fleet-deadman.timer
sudo journalctl -u caddy -u ntfy-sh -u fleet-deadman --since -1h --no-pager
```

Restart what has stopped, then send a test post from there:

```bash
sudo systemctl restart ntfy-sh caddy
sudo NTFY_TOKEN_FILE=/run/secrets/vars/shared/ntfy-alerter/token \
  "$(command -v ntfy-send)" "phone delivery check" fleet-alerts -H "Title: [TEST] phone delivery check"
```

ntfy keeps its posts on disk for a week, so the restart does not delete any.

For `AlertEvaluatorSilent`, look on magnetite instead, at `systemctl status fleet-alert.timer fleet-alert.service greptimedb`.
Its journal is `sudo journalctl -u fleet-alert --since -1h --no-pager`, and `sudo systemctl restart fleet-alert.timer` starts it again.

## Go back to the release before

You see that the trouble began with a release, or with an activation of a Mac.

### First see what runs

A server undoes a release by itself when its own check fails.
So look before you go back, or you go back one release too far.
On the server:

```bash
readlink -f /run/current-system /nix/var/nix/profiles/system
grep -E '"kind":"(converged|rejected)"' /var/log/deploy-record.jsonl | tail -n 5
```

The first line is the system that runs, and the second the one it starts from.
Each line of the record names a release: `commit` is its commit in `sciexp/vanixiets`.

| Last line of the record | It means |
|---|---|
| `rejected` | The server has already gone back, unless a post says `FAILED to roll back`. Do not go back further. |
| `converged`, and its `closure` is the system that runs | The server runs this release. |
| `converged` with another `closure` | Somebody deployed by hand or went back. Ask who, before you change anything. |

The older release to go back to is the `commit` of the last `converged` line that has another `closure`.

### Then go back

| Where | How | Depends on |
|---|---|---|
| One server, now | `just host repair <hostname> <commit>` with that older commit | a clone of `sciexp/vanixiets`, your login key, a way to the server |
| One server, from a shell on it | the commands below | only the server |
| A server that does not start | an earlier entry in the boot menu, [as above](#the-server-does-not-start) | the provider's console |
| Every server | [revert, merge and release](../configuration/release-to-the-servers.md#roll-back-a-release) | GitHub, magnetite and a release key |

**Prefer `just host repair`.**
It prints the difference, asks before it changes anything, and checks the machine key.
It then keeps releases away for 72 hours.
Run it in the folder of the flake in a clone of `sciexp/vanixiets`, because only that one has the commits of the record.
[Repair a server from a clone on your disk](repair-one-machine.md#repair-a-server-from-a-clone-on-your-disk) has its limits and says how the hold ends.

**`nixos-rebuild switch --rollback` does not keep releases away.**
The server does not take the same release twice, but it takes the next one as usual.
That one brings the fault back unless it contains the repair.
So set a hold first, as root on the server:

```bash
hold=$(od -An -N6 -tx1 /dev/urandom | tr -d ' \n')
deploy-record-append "$(jq -cn --arg host "$(hostname)" --arg id "$hold" --arg commit "<commit>" \
  '{host: $host, kind: "hold", hold: $id, by: "root on \($host)", commit: $commit, until: (now + 72 * 3600 | todate)}')"
nixos-rebuild switch --rollback
```

`<commit>` is the older one from above.
A boot entry does not set a hold either, so set one in the same way once the server runs.
Release the repair within the 72 hours, and then [end the hold](../configuration/release-to-the-servers.md#end-a-hold).

### What may not go back with it

**The secrets.**
An older system opens its secrets only with a machine key that is still on the server.
`just host repair` refuses a commit with another key.
Before the other two ways, compare the public halves yourself; the commands do not print the key itself:

```bash
sudo "$(command -v age-keygen)" -y /var/lib/sops-nix/key.txt     # on the server: one or two lines
git show <commit>:./sops/machines/<hostname>/key.json            # in the flake's folder of a clone
```

If the `publickey` of the older commit is not among those lines, go back by a release instead.

**The data.**
An older program may not read what the newer one has written.
`just host repair` shows which programs change their version; on the server itself nothing shows it.

- **totum and ironstar** check this. ironstar then serves nothing, and its journal says what would be lost by going back.
- **Kanidm** and **Rauthy** do not bring a newer database back to an older version.
- **Gitea, Matrix, Omnigent and the dashboards**: nothing here checks it. [Secure a copy](#first-secure-the-good-copy) before you go back.

### Deploy by hand

Two commands put a system on a server without waiting, and they need different things.
Run both in the folder that has `flake.nix`, the second in any clone that has the commit.
The first [refuses to start](../configuration/release-to-the-servers.md#deploy-by-hand) where that folder is the top of the clone:

| Command | Puts there | Needs |
|---|---|---|
| `just host update-ask <hostname>` | the newest signed release, and the machine key | the private network, GitHub, a root key |
| `just host repair <hostname> <commit>` | any commit of your clone | the server's address, your login key |

When magnetite is down, nothing can be built, merged or proposed for release.
`just host repair` is then the way to change a server, magnetite included: it evaluates on your Mac and builds on the server.
Nobody has checked such a commit, so read the difference before you answer `y`.
It refuses a server without a public address unless you add `--address <address>`.

### A Mac

The person at the Mac does this in Terminal, with an administrator's password.
It works while all our servers are down:

```bash
sudo darwin-rebuild --list-generations
sudo darwin-rebuild --rollback
```

[Steps on any of these Macs](repair-one-machine.md#steps-on-any-of-these-macs) says what to do when `darwin-rebuild` is not found.
Programs that Homebrew removed, because [no configuration lists them](../set-up/set-up-a-new-mac.md#before-the-first-activation), do not come back by this; install those again.

## Nobody can sign in

Two sign-in servers run on magnetite, each for its own sites:

| Sign-in server | Address | For |
|---|---|---|
| Kanidm | `accounts.scientistexperience.net` | Matrix, Gitea, Omnigent and the dashboards |
| Rauthy | `auth.scientistexperience.net` | ironstar and totum |

SSH asks neither of them, so you still reach magnetite as [above](#reach-a-server).
Look at both, and at the web server in front of them:

```bash
systemctl status kanidm rauthy-main nginx
sudo journalctl -u kanidm -u rauthy-main --since -1h --no-pager
```

- If all three stand still, magnetite has a larger fault: look at its [disk and memory](#reach-a-server) first.
- If one stopped after a release, [go back to the release before](#go-back-to-the-release-before).
- If its database is damaged, [restore it](#restore-data).

**If only Gitea refuses people**, open the dashboards at `https://obs.scientistexperience.net`, which ask Kanidm too.
When that sign-in works, Kanidm is well and Gitea is at fault:

```bash
systemctl status gitea
sudo journalctl -u gitea --since -1h --no-pager
```

**One command from a journal is safe to run.**
Rauthy does not start while an account has a password or its password rule was changed.
Its journal then ends with this sentence:

> As root, `rauthy-main forbid-passwords` removes the passwords, resets the policy and starts the server.

That takes nothing from anybody, because people sign in there with passkeys.
Do not run another command that a journal offers before you know what it does.
The one from ironstar, for example, puts an old copy in the place of newer data.

While Kanidm is away, two things still work:

- Gitea also takes its own password from accounts that have one.
- The store behind the dashboards has a page of its own, reached by SSH: [When the dashboards do not open](alerts.md#when-the-dashboards-do-not-open).

### One person cannot sign in

Do not restore anything for a lost passkey, because a restore takes back everybody's changes.

**First call the person on a number that you already have.**
Whoever writes that he has lost his passkey may be somebody else, who would get the account with the new link.

- **Kanidm**: an administrator makes [a new reset link](../people/accounts-and-sign-in.md#lost-passkey-or-credential-recovery). This needs magnetite and the administrator's password from the repository.
- **Rauthy**: the person asks for a new link on the sign-in page, and an administrator prints it.

Rauthy does not send mail here.
So run this on magnetite, in a terminal of your own, never in the window of an agent:

```bash
sudo rauthy-main link
```

Whoever holds such a link can register a passkey for that account.
Give it to that person alone, over an encrypted channel.

## Restore data

You see that something was deleted or damaged, that a service runs without its data, or that the disk is lost.

### First secure the good copy

You have time, because a new copy pushes out only the oldest one.
Last night's copy is still there after tonight's run:

| Where | What stays |
|---|---|
| On magnetite, PostgreSQL | the last two nights |
| On magnetite, Kanidm | the last seven copies |
| On magnetite, Rauthy, ironstar and totum | three days |
| In the bucket: all of these, the services' files and OmniGraph | 7 days, 4 weeks and 6 months, one copy for each |
| Automatic snapshots of the two file systems below | the last 4 hours, 3 days and 1 week |

These two snapshots keep the present state until somebody removes them, and services go on running:

```bash
sudo zfs snapshot zroot/root/nixos@keep zroot/root/omnigraph@keep
sudo zfs list -t snapshot -o name,creation zroot/root/nixos zroot/root/omnigraph
```

If it says that a snapshot exists, take another name than `keep`.
Do not delete the one that is there, because somebody may still need it.

| Snapshot of | What is in it | Where to read it |
|---|---|---|
| `zroot/root/nixos` | the data of the services, PostgreSQL's too, and the copies of Kanidm, Rauthy, ironstar and totum | `/.zfs/snapshot/<name>/` |
| `zroot/root/omnigraph` | the graphs of OmniGraph | `/var/lib/omnigraph/.zfs/snapshot/<name>/` |

The nightly copies of PostgreSQL are in a file system of their own.
Copy the good night out of `/var/backup/postgresql-nightly/`, where `<db>.prev.sql` is the older one:

```bash
sudo cp -a /var/backup/postgresql-nightly/<db>.prev.sql /root/
```

Once all is well, remove that file and your two snapshots, or the disk and OmniGraph's quota fill:

```bash
sudo zfs destroy zroot/root/nixos@keep
sudo zfs destroy zroot/root/omnigraph@keep
```

On a server installed anew, stop the nightly backups before the first night, or the empty services become the newest copy.
The commands are in step 1 of [Restoring everything onto a rebuilt host](backups-and-restoring.md#restoring-everything-onto-a-rebuilt-host).

**Leave the service running** while only a part is missing, so that others can go on.
Stop it if it goes on damaging or losing data.

### Only a part is missing

Do not restore the whole for it: that takes back what everybody else has written since.

| Lost | How to get only that part |
|---|---|
| Something in totum | totum deletes nothing that people wrote. Look at the page of its topic: a withdrawn question stands there under its own heading. |
| Something in ironstar | Its log keeps a deleted entry too, but nothing here describes how to bring one back. Write it again. |
| Rows of a PostgreSQL database | [Load the old copy beside the live one](backups-and-restoring.md#restoring-under-a-scratch-name), and copy the rows over by hand. |
| A file of Gitea, Matrix or Omnigent | Fetch the old files into a folder of their own, which is step 2 of [that procedure](backups-and-restoring.md#restoring-the-services-files), and take the file from there. |
| An entry in OmniGraph | [Open the old copy on another computer](../computers/omnigraph.md#restoring-without-the-host), and write the entry again. |
| A person or a group in Kanidm | An administrator makes it again. The person then registers a new passkey. |
| A person in Rauthy | Ask an administrator first. ironstar and totum may take a new account for another person. |

Written procedures exist only behind the three links.
For the rest, ask an administrator who knows the program.

### The whole is lost or damaged

A restore puts the copy in the place of what is there, and everything written since is gone for everybody.
So an administrator decides it, after asking the people who use the program.
Tell them to stop writing first.
Keep the damaged files until the restored ones are checked: the procedures say where they move them.

| Lost | Procedure | Depends on |
|---|---|---|
| One PostgreSQL database | [Restoring one database in place](backups-and-restoring.md#restoring-one-database-in-place) | root on magnetite; yesterday's copy is on its disk, older ones in the bucket |
| Files of Gitea, Matrix or Omnigent | [Restoring the services' files](backups-and-restoring.md#restoring-the-services-files) | root on magnetite, the bucket, and a root key for two signing and encryption keys |
| People and groups in Kanidm | [Restoring Kanidm](backups-and-restoring.md#restoring-kanidm) | root on magnetite; its disk has the last seven copies |
| People in Rauthy | [Restoring Rauthy](backups-and-restoring.md#restoring-rauthy) | root on magnetite; its disk has the copies of three days |
| What people wrote in ironstar | [Restore a backup](../computers/ironstar.md#restore-a-backup) | root on magnetite |
| What people wrote in totum | [Restoring totum](backups-and-restoring.md#restoring-totum) | root on magnetite |
| The graphs of OmniGraph | [Restoring the graph data](../computers/omnigraph.md#restoring-the-graph-data) | root on magnetite, the bucket |
| The whole server, installed anew | [Restoring everything onto a rebuilt host](backups-and-restoring.md#restoring-everything-onto-a-rebuilt-host) | a root key and the bucket |
| magnetite itself, with no replacement yet | [Restoring without magnetite](backups-and-restoring.md#restoring-without-magnetite) | a clone, a root key and the bucket |

The bucket is at Cloudflare, not on our servers.
Its copies of Kanidm, Rauthy, ironstar and totum open only with one of the two root keys or the recovery key.
If all three are gone, those copies are of no use, and the last ones are on magnetite's disk.

The copies are made at night, so up to about a day of work is missing after a restore.
[What is backed up](backups-and-restoring.md#what-is-backed-up) has the list.

## Before anything happens

Get these while all is well.
The third column checks each one without printing a secret.

| Have at hand | What it is for | Check |
|---|---|---|
| Your login key, in Bitwarden on your Mac | every SSH connection below | `ssh <hostname>.sciexp.internal true && echo ok` |
| The public address of cinnabar and magnetite | SSH without the private network | `publicIPv4` of the server's record in `modules/lib/hosts.nix` |
| A second network: your Mac in the tailnet | SSH when the private network fails | `ssh cinnabar.sciexp-tailnet.internal true && echo ok` |
| Your login at Hetzner, the provider of cinnabar and magnetite | a server that SSH does not reach | sign in to the Hetzner console once; it does not use our sign-in |
| A hardware key that holds a root key, and its PIV PIN | passwords and backups stored in the repository | `ykman piv info` shows the tries left, normally `3/3` |
| The recovery key, in the password manager | the same, when no root key is at hand | [see below](#the-recovery-key) |
| A recent clone on your disk, with its development shell built | the commands on this page | `git fetch origin && nix develop -c true` |
| For an administrator: a second computer with a clone, a root key, a release key and the login key | the same when the first one is lost | there, the command below for the root key |
| The topic `fleet-alerts` on your phone | learning of a fault | [Subscribing to fleet-alerts](alerts.md#subscribing-to-fleet-alerts) |

Your Mac joins the tailnet by [Register a host](../set-up/private-network-and-tailnet.md#register-a-host), for which cinnabar has to run.

A hardware key can carry two things with two different PINs.
The PIV PIN opens the root key, which reads secrets.
The FIDO2 PIN opens the release key, which signs releases.
Three wrong PIV PINs in a row block the first.

With the root key plugged in, this shows that it still opens a file of the repository.
The file holds test values only, and the command prints none of them:

```bash
with-root-key --alone sops decrypt secrets/test.yaml >/dev/null && echo ok
```

`with-root-key` comes with a home whose account holds a root key ([A workstation that holds a root key](../people/secrets-and-keys.md#a-workstation-that-holds-a-root-key)).

### The recovery key

The recovery key opens the same files as a root key, without hardware.
Type it only at a prompt in your own terminal, never in the window of an agent.
In `bash`, in the folder of the flake:

```bash
read -rs SOPS_AGE_KEY      # paste the key's line, then press Return; nothing is shown
export SOPS_AGE_KEY
sops decrypt secrets/test.yaml >/dev/null && echo ok
unset SOPS_AGE_KEY
```

Until the last line, every program of your account can read the key.
Afterwards, empty the clipboard with `pbcopy < /dev/null`.
While Handoff is on, a Mac shares it with your phone and your other Macs, so turn that off before you copy the key, and with it every program that records the clipboard.

