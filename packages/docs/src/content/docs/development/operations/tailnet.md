---
title: Tailnet
description: "Closing the tailnet by hand, registering a host or a phone with headscale on cinnabar, removing a member, starting again after a reinstall, and answering a failed certificate check."
---

The tailnet is a second network beside the tincr mesh, which stays the main one.
headscale on cinnabar runs it, and `modules/clan/services/headscale/README.md` says what it may and may not do.
Every command marked "on cinnabar" runs as root there.

## Shut down the tailnet

On cinnabar:

```bash
systemctl stop headscale.service
```

TCP 443 and UDP 3478 of cinnabar's public address are then closed.
The mesh and every service on it go on as before.
Members that already have a direct path to each other keep it; nobody can join, and the relay is gone.
`systemctl start headscale.service` opens it again, with the same members.

A release starts it again.
To keep it closed until the next reboot, give it a condition that is not met:

```bash
mkdir -p /run/systemd/system/headscale.service.d
printf '[Unit]\nConditionPathExists=/run/headscale-may-run\n' > /run/systemd/system/headscale.service.d/closed.conf
systemctl daemon-reload
systemctl stop headscale.service
```

`systemctl start headscale.service` must now leave it inactive; check that with `systemctl is-active headscale.service`.
Do not use `systemctl mask --runtime` here: NixOS keeps the unit in `/etc`, which goes before `/run`, so the mask has no effect.

The daily check of the certificate fails while headscale is closed, and cinnabar posts that.

To open it again:

```bash
rm /run/systemd/system/headscale.service.d/closed.conf
systemctl daemon-reload
systemctl start headscale.service
```

To take one host off the tailnet, stop its client:

- on NixOS, `systemctl stop tailscaled.service`;
- on a Mac, `sudo launchctl bootout system/com.tailscale.tailscaled`.

## Reach a server when the mesh fails

From any host that is a member:

```bash
ssh cinnabar.sciexp-tailnet.internal
ssh magnetite.sciexp-tailnet.internal
ssh pyrite.sciexp-tailnet.internal
```

These names go over the tailnet and check the same host keys as the usual names, which go over the mesh.
They are the machines' names in the tailnet.
On a host only ssh finds them, a browser or `ping` does not.
`ssh root@pyrite.sciexp-tailnet.internal` works as `ssh root@pyrite.sciexp.internal` does.
The Macs refuse every connection from the tailnet, so there is no such name for them.
When cinnabar is down, nobody new can join and the relay is gone; a host then reaches another only over a direct path.

## Register a host

1. On the host, as an administrator:

   ```bash
   sudo tailnet-join
   ```

   It prints one line that begins with `tailnet-register host`.
2. On cinnabar, run that line.
3. On cinnabar, read the result:

   ```bash
   headscale nodes list
   ```

   The host stands there with `tag:fleet` and a tag of its own name, and cinnabar with `tag:server` too.

`tailnet-register` refuses a name that is not a member in the inventory.
When the machine calls itself something else, the command removes it again.
Register cinnabar first, because phones reach the services through it.

A Mac refuses every connection from the tailnet, an echo request included.
So a Mac that shows as online but does not answer `ping` is as it should be.

## Register a phone

The phone needs the fleet's root certificate, as it does on the mesh.
On Android, one VPN runs at a time: connecting Tailscale disconnects tincapp, and the other way round.

1. Install Tailscale from the app store, and open its settings.
2. Tap Accounts.
3. In the menu with three dots, choose "Use an alternate server".
4. Enter `https://headscale.scientistexperience.net`.
   The app opens a page that shows a command with an `--auth-id`.
5. On cinnabar, read the same id from the log, and compare its last characters with the page on the phone:

   ```bash
   journalctl -u headscale.service -n 100 | grep -o 'register/hskey-authreq-[^ ]*'
   ```

6. On cinnabar, with the id in place of `<id>`:

   ```bash
   tailnet-register phone cameron <id>
   ```

   Do not run the command the page shows: it takes any user name.
7. In the app's settings, turn "Allow incoming connections" off.
8. Open `https://ntfy.sciexp.internal` on the phone, once on a mobile network.

The names `ntfy.sciexp.internal` and `matrix.sciexp.internal` open on the mesh too, so the phone's applications stay as they are when it goes back to tincapp.

`matrix.sciexp.internal` is another server than `matrix.scientistexperience.net`:

| | `matrix.sciexp.internal` | `matrix.scientistexperience.net` |
|---|---|---|
| Runs | on cinnabar, as tuwunel | on magnetite, as Synapse |
| Reached | only on the mesh and the tailnet | from the internet |
| Sign in | with a user name and a password of its own | with the account at accounts.scientistexperience.net (Kanidm) |
| Matrix IDs end in | `:matrix.vanixiets.internal` | `:matrix.scientistexperience.net` |

An account, a room or a message on one does not exist on the other, because neither server exchanges messages with others.
To use the first, enter `https://matrix.sciexp.internal` as the homeserver in a Matrix app.

## Remove a member

On cinnabar, find the number of the member and delete it:

```bash
headscale nodes list
headscale nodes delete --identifier <number>
```

A lost phone is removed this way; it reaches nothing from then on.

## After a reinstall

A reinstalled host has new keys: delete its old entry on cinnabar, then register it again.

After a reinstall of cinnabar every member registers again, because `/var/lib/headscale` holds the server's keys and the list of members, and no backup of it exists.
The control server's certificate comes by itself at the first connection.

## The certificate check failed

`headscale-certificate-check.service` runs daily on cinnabar and posts a notice when it fails.
Its log says which of two things it found:

- "no certificate the system's roots vouch for": headscale does not run, or it never obtained a certificate.

  Look whether `headscale.scientistexperience.net` still points to cinnabar's public IPv4 address, and read headscale's log for `acme`.
- "headscale has not renewed its certificate": fewer than 14 days are left.
  Restart headscale, open `https://headscale.scientistexperience.net/health`, and start the check again.
