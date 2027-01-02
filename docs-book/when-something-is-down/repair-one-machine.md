# Repair one machine

These are the ways to a computer of ours when the private network is down there, or when a release or an activation has broken it.
[First steps](first-steps.md) helps you find out what is broken.

| Computer | Way |
|---|---|
| cinnabar, magnetite | [the public address](#servers-at-their-public-address), and if SSH is gone the console at Hetzner, the provider |
| pyrite | [its home network](#pyrite-in-the-home-network), or from elsewhere [iroh](#pyrite-over-iroh) |
| argentum, rosegold, stibnite | [the person at the machine](#macs-the-person-at-the-machine) |

## Servers at their public address

`just host repair` reaches a server at its public address, without the private network.
When SSH does not answer either, use [the console](first-steps.md#the-server-does-not-start).

### Repair a server from a clone on your disk

`just host repair` puts any commit of a clone on one NixOS server.
It needs your login key and no root key.
The private network, the build service and the merge queue may all be down, and GitHub too, unless the commit needs an input of the flake that your Mac has never fetched.

1. Commit the repair in a clone. You need not push it.
2. In your own terminal, in the folder of the flake, with Bitwarden unlocked:

   ```bash
   just host repair <hostname> <commit>
   ```

3. Read the difference that it prints, and answer `y`. Anything else changes nothing.
4. If the activation reports a failure, the command shows the end of the log and asks whether to keep the system. Without a `y` within 90 seconds the server goes back.
5. Read the result. `deployed` means that the server runs the repair and starts from it. `rolled-back` means that it runs what it ran before.

Your Mac evaluates the system, and the server builds it.

A minute after the switch, the command compares the server with its state before.
If something new has failed, the server goes back at once.
If it takes no new login, it goes back by itself 5 minutes after the switch has ended.

Afterwards the server takes no release for 72 hours, and a post on `fleet-alerts` says so.
The command prints how to end this hold, and which commit of `main` a release has to contain for this server.
End the hold once such a release exists: earlier, the next release brings the fault back.

It cannot help:

- a server without SSH, with a full disk, or whose Nix does not work. Use the console and an earlier system there.
- when the commit names another machine key than the server holds. It refuses, and `just host update-ask <hostname>` is the way.
- with a change that needs a restart, for which the post says `switch inhibitor`. It fails here as [in a release](../configuration/release-to-the-servers.md#a-release-that-needs-a-restart).

### The rules for the release branches

Two rules at GitHub protect `deploy`, the branch from which the servers take releases, and `deploy-proposed`, on which a commit is offered for a release.
This shows who may pass them:

```bash
gh api repos/sciexp/vanixiets/rulesets/28801596 --jq .bypass_actors
gh api repos/sciexp/vanixiets/rulesets/28801603 --jq .bypass_actors
```

The first lists only a `DeployKey`, and the second nothing.
If there is another entry, find out who added it, and remove it without changing the rest of the rule.

## pyrite in the home network

A Mac in the same network reaches pyrite at the address that the router gave it:

```bash
just host repair pyrite <commit> --address <address>
```

Look the address up on the router or on pyrite each time, because it can change.
Without `--address` the command refuses, since no address of pyrite outside the private network is recorded.
Run it in Terminal, or in another program that macOS lets into the local network.

## pyrite over iroh

iroh connects two computers through their routers, or through its relays where that fails.
pyrite waits for such connections and passes them to SSH.
In a clone of this repository on your Mac, in bash:

```bash
ticket="$(clan vars get pyrite p2p-ssh-iroh-iroh/ticket)"
dumbpipe="$(nix build --no-link --print-out-paths nixpkgs#dumbpipe)/bin/dumbpipe"
clan ssh pyrite --ssh-option ProxyCommand "$dumbpipe connect $ticket"
```

Without the option, `clan ssh pyrite` takes the private network.
To put a commit of `main` on pyrite the same way:

```bash
clan machines update pyrite --target-host "ssh://root@pyrite?ProxyCommand=$dumbpipe connect $ticket" \
  --flake "git+file://$PWD?rev=<commit>"
```

The ticket is public, so SSH alone decides who gets in.
pyrite accepts keys only, and a check fails if that changes.

## Macs: the person at the machine

Nobody reaches a Mac from outside when the private network is down there, so the person at the Mac goes back to the configuration before.

### Steps on any of these Macs

You need the password of an administrator of that Mac.

| Mac | Account of the administrator |
|---|---|
| argentum, rosegold | `cameron`, or your own account if macOS calls it an administrator |
| stibnite | `crs58` |

1. Log in and open the app Terminal.
2. See which configurations there are. The present one is marked `(current)`:

   ```bash
   sudo darwin-rebuild --list-generations
   ```

3. Go back to the one before:

   ```bash
   sudo darwin-rebuild --rollback
   ```

   If `darwin-rebuild` is not found, start the earlier configuration itself. `<N>` is the number just before the current one in the list, or try the numbers that `ls /nix/var/nix/profiles` shows:

   ```bash
   sudo /nix/var/nix/profiles/system-<N>-link/activate
   ```

4. Restart the Mac.
5. Tell an administrator of ours the Mac's name, the numbers from step 2, and whether it works again.
