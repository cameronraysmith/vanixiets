---
title: Break-glass recovery
description: "Reaching or recovering each fleet host when the overlay network fails: the VPSes over their public addresses, pyrite in the home network or over iroh, the Macs by the person at the machine booting the previous nix-darwin generation, and pixel11 by the operator at the phone."
---

This runbook is for the moment the overlay network (the mesh) is down for a host, or a deploy has broken it there.
Every host the operator administers remotely has a recovery path that does not depend on the mesh, chosen per host class in the `migrate-mesh-to-tincr` design (D4).

| Host class | Hosts | Recovery path |
|---|---|---|
| VPS with a public address | cinnabar, magnetite (and galena, scheelite when provisioned) | SSH on the public address, the provider console, clan `emergency-access` for boot failures |
| NixOS behind an address-translating router | pyrite | at home, its address in the home network (see "pyrite in the home network"); away from home, SSH over iroh from stibnite (see "pyrite over iroh") |
| darwin laptops of other people | argentum, rosegold | the person at the machine boots the previous nix-darwin generation (see "Macs: the person at the machine") |
| darwin, the operator's own | stibnite | the operator at the machine, with the same steps |
| Android phone | pixel11 | the operator at the phone: complete tincapp's `hosts/` (see "pixel11") |

blackphos is a reserved name in the nix-darwin laptop class with no machine and no person behind it, so it has no recovery path until a machine takes the name.

## VPSes over their public address

`just host repair` reaches a VPS at its public address, without the mesh.
If SSH itself is gone, use the provider console (Hetzner for cinnabar and magnetite, GCP for galena and scheelite).

### Repair a server from a clone on your disk

`just host repair` puts any commit of a clone on one NixOS server.
It needs neither the mesh nor nixbot, the merge queue or magnetite, and it needs GitHub only for a flake input this Mac never fetched.
It uses the login key as it is, and needs no root key.

1. Commit the repair in a clone, with git or jj. It need not be pushed.
2. In your own terminal, in the flake's directory of that clone, with Bitwarden unlocked:

   ```bash
   just host repair <host> <commit>
   ```

   `--address <address>` dials another address than the recorded one.
3. Read the difference it prints, and answer `y`. Anything else changes nothing.
4. When the activation reports a failure, it shows the end of the log and asks whether to keep the system. Without a `y` within 90 seconds the server returns.
5. Read the result. `deployed` means that the server runs the repair and starts from it. `rolled-back` means that it runs what it ran before.

The system is evaluated on the Mac and built on the server.

A minute after the switch, the command looks at the server and compares it with its state before the repair: a unit that had failed already does not count.
When something new fails, the server returns to its previous system at once; when it takes no new login, it returns by itself 5 minutes after the switch has ended.
The server's own check of a release asks more: there, a failed activation step, a stopped telemetry collector, or a forge or cache that does not answer rejects the release too.

Afterwards the server takes no release for 72 hours, and a post on `fleet-alerts` says so.
The report prints the command that ends this hold, and the oldest commit of `main` to release for this server.
End the hold once a release exists that contains the repair: earlier, the next release brings the fault back.

The command refuses a commit that names another machine key than the server holds; that takes `just host update-ask <host>`.
It cannot help a server without SSH, with a full disk, or whose Nix does not work: use the console and the previous generation there.
A change that needs a restart (`switch inhibitor`) fails here as it does in a release.

### Rulesets after a rollback of magnetite

After any rollback of magnetite's system, to an older generation or by deploying an older commit, read back the bypass actors of the two rulesets on `deploy` and `deploy-wave-*`.
Do this because a gitea-mq from before its ruleset patch adds its App to every branch ruleset at its first start, and nothing alerts on it.
These commands print the bypass actors:

```bash
gh api repos/sciexp/vanixiets/rulesets/28801596 --jq .bypass_actors
gh api repos/sciexp/vanixiets/rulesets/28801603 --jq .bypass_actors
```

The first lists only `DeployKey` and the second nothing; any other actor is the gitea-mq App re-added, to remove with an update that keeps every other field of the ruleset.

## pyrite in the home network

With the mesh down, a machine in the same network as pyrite reaches it at the address the home router gave it:

```bash
just host repair pyrite <commit> --address <address>
```

Read the address on the router or on pyrite each time, because it can change.
The registry has no address for pyrite outside the mesh, so without `--address` the command refuses.
Run it in Terminal.app or another program that macOS lets into the local network.
Away from home, use iroh.

## pyrite over iroh

pyrite runs a `p2p-ssh-iroh` listener (clan instance `iroh`, `modules/clan/inventory/services/p2p-ssh-iroh.nix`) that forwards iroh connections to its sshd.
iroh punches through address-translating routers itself and falls back to its relays, so it does not depend on the mesh.
The client is the `clan` CLI on stibnite; nothing is installed for it on stibnite beyond the CLI, which fetches `dumbpipe` through nix.

pyrite keeps `deploy.targetHost` on the mesh in the inventory, and `clan ssh` always prefers an inventory target over every network, so a plain `clan ssh pyrite` never uses iroh.
`clan ssh` has no option to choose a network, so the break-glass session passes the iroh tunnel as the SSH `ProxyCommand`, from a vanixiets checkout on stibnite:

```bash
ticket="$(clan vars get pyrite p2p-ssh-iroh-iroh/ticket)"
dumbpipe="$(nix build --no-link --print-out-paths nixpkgs#dumbpipe)/bin/dumbpipe"
clan ssh pyrite --ssh-option ProxyCommand "$dumbpipe connect $ticket"
```

With a `ProxyCommand`, SSH never resolves pyrite's mesh name, so the session works with the mesh stopped.
To deploy over the same tunnel, give the option in the target override; clan reads SSH options from the query of an `ssh://` target and passes them to `nix copy` as well:

```bash
clan machines update pyrite --target-host "ssh://root@pyrite?ProxyCommand=$dumbpipe connect $ticket" \
  --flake "git+file://$PWD?rev=<main commit>"
```

The ticket is public by design: it is a non-secret var committed to this repository, so anyone holding it reaches pyrite's sshd through iroh's relays.
SSH authentication is then the only guard, which is why iroh on pyrite requires sshd to accept keys only.
At the time of writing pyrite's sshd has `PasswordAuthentication = false` and `PermitRootLogin = "prohibit-password"`, and also `KbdInteractiveAuthentication = true` (the NixOS default) with `UsePAM = true`.
PAM denies every keyboard-interactive attempt, because pyrite's `sshd` auth stack is a single `auth required pam_deny.so`, but a `sufficient` rule added to that stack later (such as a global u2f switch) would open this login path.
Evidence: `logs/cam109-evidence/7.2-iroh-prereqs-20261117-205427.log` and `docs/notes/development/hardware/pyrite-fido2-login-design.md`.
The listener is not deployed until `KbdInteractiveAuthentication = false` is in force on pyrite, which removes that path.
The alternative is to keep the ticket secret: set `clan.core.vars.generators.p2p-ssh-iroh-iroh.files.ticket.secret = lib.mkForce true` in pyrite's configuration and regenerate the generator, so the ticket is stored encrypted for the admins and `clan vars get` decrypts it on stibnite; the commands above are unchanged.

Whether iroh stays is decided by evidence: `clan ssh pyrite` over it succeeding with `tincr-vanixiets` stopped on pyrite and pyrite behind an address-translating router.

## Macs: the person at the machine

iroh has no darwin module, and the Macs of other people have no second transport, so their recovery path is a person at the machine undoing the last change and then telling the operator.
A nix-darwin deploy that breaks the mesh, or anything else, is undone by switching back to the previous generation, which is the configuration the Mac ran before that deploy.

The steps need an administrator password on that Mac.
The nix-darwin administrator account is named per Mac below; if the person's own account is an administrator, their own password works too.

### Steps on any of these Macs

1. Log in and open Terminal (Spotlight: press Command and Space, type `Terminal`, press Return).
2. List the generations, to see which one is current:

   ```bash
   sudo darwin-rebuild --list-generations
   ```

3. Switch back to the previous generation:

   ```bash
   sudo darwin-rebuild --rollback
   ```

   If `darwin-rebuild` is not found, the broken generation has lost it; run the previous generation's own activation instead, where `<N>` is the number listed just before the one marked `(current)` in step 2's list:

   ```bash
   sudo /nix/var/nix/profiles/system-<N>-link/activate
   ```

4. Restart the Mac (Apple menu, Restart).
5. Report to the operator: the Mac's name, the generation numbers from step 2, and whether the Mac works again (internet, and the operator can reach it).

### argentum

The person at the machine is christophersmith; the nix-darwin administrator account is `cameron`.
Follow the steps above to boot the previous generation of argentum, then report.

### rosegold

The person at the machine is janettesmith; the nix-darwin administrator account is `cameron`.
Follow the steps above to boot the previous generation of rosegold, then report.

### stibnite

The operator is the person at the machine (account `crs58`) and follows the same steps to boot the previous generation.

## pixel11

pixel11 joins the mesh through tincapp, which keeps its own copy of the mesh's host files in `hosts/` of its network directory.
tincapp is a C tinc client: it asks for an unknown member's key with `REQ_PUBKEY`, which tincr refuses (`REQ_PUBKEY/ANS_PUBKEY unsupported - provision hosts/<name> with Ed25519PublicKey` in the member's journal), so the phone reaches only the members whose files it holds.
After the join it holds only cinnabar's file and its own.

To give the phone every member:

1. Build the phone's files with `nix build .#tincapp-network-pixel11`.
2. Copy them into tincapp's network directory through tincapp's "Edit configuration", using Android's Files app; Termux cannot write there, because Android gives each app private storage.
3. Check that `hosts/` lists a file for every member, not only cinnabar and the phone.
4. Disconnect and reconnect the network in tincapp.

Repeat the copy whenever a member is added or rekeyed.

`network.conf` routes `2000::/128` into the VPN only to satisfy Android's address-family check.
Android's resolver asks for AAAA records only if a socket to `2000::` gets a source address, and every mesh name has only an AAAA record.
Without the route, Java apps such as ntfy therefore cannot resolve mesh names on an IPv4-only network.
The route can go once the mesh has IPv4 addresses or the phones move to headscale.

Android runs one VPN at a time, so connecting another VPN app drops the mesh.
