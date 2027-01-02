# The private network and the tailnet

Two networks of our own join our computers.
The **private network** is the main one: it runs on the program tincr, every computer of ours is in it, and names such as `magnetite.sciexp.internal` and our internal sites use it.
The **tailnet** is the spare one: cinnabar runs it with headscale, members use the Tailscale client, and it still works when the private network has a fault.

| You want to | Go to |
|---|---|
| bring a Mac into the private network | [Join the private network](set-up-a-new-mac.md#join-the-private-network) |
| bring a server into it | [Add a computer](../computers/add-a-computer.md#joining-the-private-network) |
| bring a phone into it | [A phone in the private network](#a-phone-in-the-private-network) |
| reach a server while the private network is down | [Reach a server over the tailnet](#reach-a-server-over-the-tailnet) |
| bring a computer or a phone into the tailnet | [Register a host](#register-a-host), [Register a phone](#register-a-phone) |
| lock out a lost device | [Remove a member](#remove-a-member) |
| close the tailnet | [Shut down the tailnet](#shut-down-the-tailnet) |

Every command marked "on cinnabar" runs as root there.

## A phone in the private network

An Android phone uses the app tincapp, which keeps a file for each computer that it may reach.
After joining it has only cinnabar's, so give it the others.
For a phone that is named `<phone>` in the configuration:

1. Build its files in a clone: `nix build .#tincapp-network-<phone>`. They hold no private key.
2. Copy them into tincapp's folder for the network with Android's Files app, which tincapp opens under "Edit configuration". Other apps cannot write there.
3. See that `hosts/` has a file for each computer.
4. Disconnect the network in tincapp, and connect it again.

Do the same again when a computer is added or gets a new key.

Android runs one VPN at a time.
Connecting Tailscale or another VPN therefore disconnects the private network, and the other way round.

## Reach a server over the tailnet

From any computer that is a member:

```bash
ssh cinnabar.sciexp-tailnet.internal
ssh magnetite.sciexp-tailnet.internal
ssh pyrite.sciexp-tailnet.internal
```

SSH checks the same host keys as with the usual names.
Only SSH knows these names; a browser or `ping` on a computer does not.
The Macs refuse every connection from the tailnet, so they have no such name.

While cinnabar is down, nobody can join, and two members reach each other only if they have a direct path.

## Register a host

1. On the host, as an administrator, run `sudo tailnet-join`. It prints one line that begins with `tailnet-register host`.
2. On cinnabar, run that line.
3. On cinnabar, run `headscale nodes list`. The host stands there with `tag:fleet` and a tag of its own name, and cinnabar with `tag:server` too.

`tailnet-register` refuses a name that the configuration does not have as a member.
Register cinnabar first, because phones reach our sites through it.

A Mac that shows as online and does not answer `ping` is in order.

## Register a phone

The phone has to trust our root certificate: see step 1 of [Subscribing to fleet-alerts](../when-something-is-down/alerts.md#subscribing-to-fleet-alerts).

1. Install Tailscale from the app store, and open its settings.
2. Tap Accounts, and in the menu with three dots choose "Use an alternate server".
3. Enter `https://headscale.scientistexperience.net`. The app opens a page with a command that has an `--auth-id`.
4. On cinnabar, read the same id from the log, and compare its last characters with the page on the phone:

   ```bash
   journalctl -u headscale.service -n 100 | grep -o 'register/hskey-authreq-[^ ]*'
   ```

5. On cinnabar, with that id:

   ```bash
   tailnet-register phone cameron <id>
   ```

   Do not run the command that the page shows, because it takes any user name.
6. In the app's settings, turn "Allow incoming connections" off.
7. Open `https://ntfy.sciexp.internal` on the phone, once while it is on a mobile network.

The phone's apps need no change: `ntfy.sciexp.internal` and `matrix.sciexp.internal` open in both networks.

### Two Matrix servers

| | `matrix.sciexp.internal` | `matrix.scientistexperience.net` |
|---|---|---|
| Runs on | cinnabar | magnetite |
| Opens | only in our two networks | from the internet |
| You sign in with | a user name and password of its own | your [account](../people/accounts-and-sign-in.md) |
| Names end in | `:matrix.vanixiets.internal` | `:matrix.scientistexperience.net` |

They exchange nothing: an account, a room or a message on one does not exist on the other.

## Remove a member

On cinnabar, find the number of the device, and delete it:

```bash
headscale nodes list
headscale nodes delete --identifier <number>
```

It reaches nothing over the tailnet from then on.
For a lost device, [the other steps](../when-something-is-down/a-computer-is-lost-or-stolen.md) matter too.

## After a reinstall

A computer that was installed anew has new keys: remove its old entry, and register it again.

After a reinstall of cinnabar every member registers again, because the new server has its own keys and its own list of members.

## Shut down the tailnet

On cinnabar, this closes the two ports of the tailnet, until somebody starts the service again or a release does:

```bash
systemctl stop headscale.service
```

The private network goes on as before.
Members with a direct path to each other keep it.

To keep it closed until the next restart of cinnabar, give the service a condition that does not hold:

```bash
mkdir -p /run/systemd/system/headscale.service.d
printf '[Unit]\nConditionPathExists=/run/headscale-may-run\n' > /run/systemd/system/headscale.service.d/closed.conf
systemctl daemon-reload
systemctl stop headscale.service
```

Now `systemctl start headscale.service` must leave it inactive; `systemctl is-active headscale.service` shows that.
`systemctl mask --runtime` has no effect here.
While it is closed, the daily check of its certificate fails and posts a notice.

To open it again:

```bash
rm /run/systemd/system/headscale.service.d/closed.conf
systemctl daemon-reload
systemctl start headscale.service
```

To take a single computer off the tailnet, stop its client:

- on NixOS: `systemctl stop tailscaled.service`
- on a Mac: `sudo launchctl bootout system/com.tailscale.tailscaled`

## When headscale-certificate-check fails

It runs once a day on cinnabar.
`journalctl -u headscale-certificate-check` shows one of two findings:

- `no certificate the system's roots vouch for`: headscale does not run, or it never got a certificate. See whether `headscale.scientistexperience.net` still leads to cinnabar, and read headscale's log for `acme`.
- `headscale has not renewed its certificate`: fewer than 14 days are left. Restart headscale, open `https://headscale.scientistexperience.net/health`, and start the check again.
