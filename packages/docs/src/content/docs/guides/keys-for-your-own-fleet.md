---
title: Keys for your own fleet
description: "For whoever copies this structure for machines of their own: which keys it needs, how to make them on hardware, where each is registered, which encrypted files must be made anew, and how to check the result without reading a secret."
sidebar:
  order: 11
---

A copy of this repository cannot read one of our secrets, and as it stands its machines let us in.
This guide gives such a copy its own keys, for a platform of your own or for a second organization.
To add a Mac and its owner to our fleet, go to [Getting started](/guides/getting-started/) instead, and for a server to [Host onboarding](/guides/host-onboarding/).

**This guide does not lead to a working fleet yet.**
Steps 1 to 5 give you keys of your own, registered in your copy.
Step 6 then needs the first values in an empty `vars/`, and how to make those is not established.
So do not delete our `vars/` or install a machine before you have solved that.
[Not described yet](#not-described-yet) lists this and the other gaps.

Nobody has followed the guide from beginning to end either.
Our own hardware keys were made with the programs and settings of steps 1 and 3.
The order of the other steps follows from what each file and check reads.

## Before you start

- **Do not install a machine from an unchanged copy.** Each server admits our login keys as `root`.
- Each machine that follows releases takes those that we sign, until your release keys replace ours.
- **Work in a clone that you can throw away.** PINs and keys made on a YubiKey stay there.
- **Decide whether the repository is public.** Ours is, so everybody can copy our encrypted files and keep them.
- **You can do all of this alone.** You do not need a key, a password or an administrator of ours.

You need:

- two YubiKeys of the 4 or 5 series, so that you can lose one. Ours are 5C Nano;
- a password manager, for the recovery key;
- a workstation for each YubiKey, or one for both with [a detour](#one-computer-with-two-yubikeys);
- a builder for `x86_64-linux`, or a build service, for three of the checks.

On a Mac without a configuration from here, this opens a shell with the programs for steps 1 to 3.
Run it in the folder of the flake; it takes the versions that the flake has pinned:

```bash
nix shell --inputs-from . nixpkgs#age-plugin-yubikey nixpkgs#yubikey-manager nixpkgs#age .#ssh-sk
```

The later steps use the development shell, `nix develop`, which has `clan`, `sops`, `age` and `just`.

## The keys

| Key | Where its private half is | What it does | Registered in |
|---|---|---|---|
| Root key, two | on a YubiKey, in its PIV part | opens every encrypted file | `modules/home/security/root-key/`, `operator.nix`, `.sops.yaml`, `sops/users/root/` |
| Recovery key | in the password manager | opens every encrypted file without hardware | `operator.nix`, `.sops.yaml`, `sops/users/recovery/` |
| Release key, two | on a YubiKey, in its FIDO2 part | signs what the machines may run | `steeringKeys` in `modules/home/users/<user>/meta.nix` |
| Login key | in the password manager's SSH agent | SSH to each machine | `loginKeys` in the same file |
| Home key, one for each account and computer | in a file of that account | opens that person's own secrets | `operator.nix`, `.sops.yaml` |
| Machine key, one for each machine | on the machine, and encrypted in the repository | opens that machine's secrets | `sops/machines/<hostname>/`, `machines.nix`, `.sops.yaml` for NixOS |

`operator.nix` and `machines.nix` are in `modules/lib/secret-rotation/`.
The keys with which people sign commits are made in step 6, with the other generated values.
[Secrets management](/guides/secrets-management/) explains how all these keys work together.

## Step 1: make the root keys

Do this once for each YubiKey, with only that one plugged in.

**A YubiKey in use may already hold keys.**
Look first, and do not overwrite what you still need:

```bash
ykman list
ykman piv info
```

The commands below write into slot 1 of the plugin, which `ykman piv info` lists as slot 82.
If that slot is in the list, it is in use: take slot 2 instead, which is 83 in the list.

Set a PIN and a PUK, the code that frees a blocked PIN, and make them differ.
Without this the plugin sets both to one value.
Both commands first ask for the present value, which on a new YubiKey is the one that Yubico documents.
Write both on paper: after three wrong tries of each, the root key on this YubiKey cannot be used any more.

```bash
ykman piv access change-pin
ykman piv access change-puk
```

Then make the key.
The command asks for the PIN, and changes the factory's management key to one that the PIN protects.
The file it fills has no secret: it only names the key, and it belongs in the repository.

```bash
serial=<serial>            # from ykman list
age-plugin-yubikey --generate --serial "$serial" --slot 1 \
  --name "root-<hostname>-$serial" --pin-policy once --touch-policy always \
  > "modules/home/security/root-key/$serial.txt"
```

Never use `--pin-policy never`: one part of the key would then lie on the YubiKey unprotected.
With the two policies above, each file you open takes a touch, and the PIN is asked for once or more often.

Show what the YubiKey holds now, and compare its `Recipient` with the one in the file:

```bash
age-plugin-yubikey --identity --serial "$serial" --slot 1
```

Delete our two files in `modules/home/security/root-key/`.

### One computer with two YubiKeys

The configuration attaches at most one YubiKey to a computer.
With one computer, attach the first in step 4, and register the second without an attachment.
Wherever this guide says `with-root-key --alone`, name the second one's file instead:

```bash
SOPS_AGE_KEY_FILE="$PWD/modules/home/security/root-key/<second serial>.txt" \
  sops decrypt secrets/test.yaml >/dev/null && echo ok
```

The check `root-key-stub` expects two attached YubiKeys, so it fails until you change it.

## Step 2: make the recovery key

It opens everything when both YubiKeys are gone.
No program here makes it, so this is done by hand.
Whoever opens the password manager can use it without hardware, so protect that account accordingly.

**First keep the clipboard on this Mac.**
While Handoff is on, a Mac shares it with your iPhone, your iPad and your other Macs.
Turn Handoff off in System Settings, under General, AirDrop & Handoff, and also any program that records the clipboard.

On a Mac, this puts the private half on the clipboard and the public half into a file:

```bash
age-keygen -pq 2> /tmp/recovery.pub | pbcopy
```

1. Paste the clipboard into a new entry of the password manager, and keep only the line that begins with `AGE-SECRET-KEY`. The lines before it are comments. Save the entry.
2. Empty the clipboard with `pbcopy < /dev/null`. Only then turn Handoff on again.
3. Check that the entry makes the same public half, as below.

```bash
read -rs key      # in bash: paste the line that begins with AGE-SECRET-KEY, and press Return
[ "Public key: $(printf '%s\n' "$key" | age-keygen -y)" = "$(cat /tmp/recovery.pub)" ] && echo same
unset key
```

It must print `same`.
Keep the public half in `/tmp/recovery.pub`, which begins with `age1pq1`, for step 4.

## Step 3: make the release keys

Without a release key of yours, no machine takes a change by itself.
Set the FIDO2 PIN of each YubiKey, which is another one than the PIV PIN, and make the key on it:

```bash
ykman fido access change-pin
dir=$(mktemp -d)
ssh-keygen-sk -t ed25519-sk -O resident -O verify-required \
  -O application=ssh:vanixiets-steering -C "<user> release" -f "$dir/release"
cat "$dir/release.pub"
rm -r "$dir"
```

The key stays on the YubiKey, and the release program reads it from there, so nothing in the folder is needed later.
Keep the line that `cat` prints for step 4.
Do the same with the second YubiKey.

Test each one before you rely on it, with only that one plugged in.
This reads the key back from the YubiKey and signs the word `test`, with the FIDO2 PIN and a touch:

```bash
dir=$(mktemp -d)
(cd "$dir" && ssh-keygen-sk -K -N '' && cat ./*.pub &&
  echo test | ssh-keygen-sk -Y sign -n test -f id_ed25519_sk_rk_vanixiets-steering >/dev/null && echo ok)
rm -r "$dir"
```

It must print `ok`, and the long middle part of the line must be the one you kept.

## Step 4: register the public halves

Everything later is encrypted for these keys, so they come before any secret.

**First add your own accounts and machines**, so that the configuration still has some when ours are gone.
Take the changes to files from these pages, and not their steps for submitting a change to us:

- a person: [Add yourself](/guides/getting-started/#add-yourself);
- a Mac: [Add the Mac](/guides/getting-started/#add-the-mac);
- a server: [Adding a host to the configuration](/guides/host-onboarding/#adding-a-host-to-the-configuration).

Then remove ours: the entries for our people, machines and keys in the files below, and the whole folder `sops/`.
Leave `vars/`, because the configuration reads public values from it.

| File | What to write |
|---|---|
| `modules/lib/secret-rotation/operator.nix`, `readerKeys` | `root-<hostname>-<serial> = rootKey "<serial>" "<hostname>";` for each YubiKey, and the new recipient under `recovery`. Put your account in each `holder`, which `rootKey` sets to ours. |
| the same file, `flake.secretRotation.secrets` | `"outside:reader-<name>" = reader "yubikey" "<name>";` for each root key, and the entry for `recovery`. A reader key without such an entry fails a check. |
| `.sops.yaml` | one anchor for each key, with the name it has in `readerKeys`; both root keys and `recovery` in every rule |
| `modules/lib/host-users.nix` | `rootKey.serial = <serial>;` at the account that uses the YubiKey, at most one for each computer; the computer needs the tag `workstation` |
| `modules/home/users/<user>/meta.nix` | the two release keys as `steeringKeys`, and your login keys as `loginKeys`. `attachKeys` names phones that open a terminal: list only your own. |
| `modules/lib/fleet-convergence.nix` | `operator`, the account whose `steeringKeys` count, and `source.address`, the repository your machines follow |
| `modules/lib/login-key-floor.nix`, `modules/lib/login-envelope.nix`, `modules/system/admins.nix` | your account in place of `crs58`, which each of them names |
| `updateHosts` in `pkgs/by-name/with-sops-identity/package.nix` | the machines you deploy by hand |

The recipient of a root key stands in the file of step 1, in the line `Recipient:`.
`operator.nix` reads it from there, and `.sops.yaml` needs it written out.

Then tell clan, which makes the files below `sops/`.
Both root keys belong to one user, `root`, and every secret is encrypted for the group `custodians`:

```bash
recipient() { sed -n 's/^#  *Recipient: //p' "modules/home/security/root-key/$1.txt"; }
clan secrets users add root --age-key "$(recipient <first serial>)"
clan secrets users add-key root --age-key "$(recipient <second serial>)"
clan secrets users add recovery --age-key "<public half from step 2>"
clan secrets groups add-user custodians root
clan secrets groups add-user custodians recovery
```

If the flake is a folder of a larger repository, clan needs [its path, a fresh clone, and your `git add`](/guides/secrets-management#where-this-flake-is-a-folder-of-a-larger-repository).

## Step 5: make the home keys

Each account makes its key itself, on the computer where it is used, and never copies it: [Workstation age key](/guides/secrets-management#workstation-age-key).
Register the public half in three places:

1. `readerKeys` in `operator.nix`, as `<user>-home-<hostname>`, like the entries there.
2. In the same file, `"outside:reader-<user>-home-<hostname>" = reader "workstation" "<user>-home-<hostname>";`.
3. `.sops.yaml`, as an anchor of that name, and in the rule for that person's secrets.

On NixOS, the home key lies encrypted in `secrets/bridge/` instead.
Ours serves one person; [Changing recipients and rotating keys](/guides/secrets-management#changing-recipients-and-rotating-keys) says how such a file is made.

## Step 6: make every secret anew

**Do not begin this step before you have a way to fill an empty `vars/`.**
The configuration reads some of its public values while clan evaluates it, such as each person's public signing key.
Without them it may not evaluate any more, and no way around that is established.

Your keys cannot open our encrypted files, and re-encrypting a file needs a key that opens it.
So `just secrets update-all-keys` and `replace-keys-and-reencrypt` do not help here.

First name your root key, because a command that reads a secret needs it from now on.
The file is the one of step 1, and the plugin comes from the shell of [Before you start](#before-you-start):

```bash
export SOPS_AGE_KEY_FILE="$PWD/modules/home/security/root-key/<serial>.txt"
```

Later, `with-root-key --alone` in front of a command does this.
That program comes with the first activation of a home that has a `rootKey`.

Then delete each of these files and make it again:

| Files | How they are made again |
|---|---|
| `sops/secrets/<hostname>-age.key` and `sops/machines/<hostname>/` | by `clan vars generate <hostname>`, when the machine has no key yet |
| `vars/per-machine/` and `vars/shared/` | by the same command, for each machine; it asks for what it cannot make, such as a token of a service |
| `sops/secrets/hetzner-api-token`, `cloudflare-api-token`, `gcp-service-account-json`, `tf-passphrase` | by hand: `clan secrets set <name> --group custodians`, for the providers you use |
| `secrets/home-manager/users/<user>/secrets.yaml` | by hand, by each person: `sops <file>` |
| `secrets/shared.yaml`, `secrets/test.yaml`, `secrets/clusters/local/` | by hand: `sops <file>`, with your own values, where you need them |
| `secrets/bridge/` | by hand, as in step 5 |
| `terraform/terraform.tfstate` and its backup | not made by you: delete both, since they describe our rented servers |

Keep a `secrets/test.yaml` with made-up values, because the checks below use it.

The public values in `vars/`, such as host keys and certificates, belong to our secret ones, so they have to be made anew as well.

After `clan vars generate`, register the public half of each machine key from `sops/machines/<hostname>/key.json`:

- in `modules/lib/secret-rotation/machines.nix`, for every machine;
- in `.sops.yaml`, for a NixOS machine.

## Check before you install a machine

These checks do not print a secret.

**Our login keys do not open your machines.**
This lists every key that an account of a machine accepts, and the keys that a server accepts while it starts.
It builds nothing, and took about a minute for our ten machines:

```bash
login_keys() {
  for set in nixosConfigurations darwinConfigurations; do
    for host in $(nix eval --json ".#$set" --apply builtins.attrNames | jq -r '.[]'); do
      nix eval --json ".#$set.$host.config" --apply 'c:
        builtins.mapAttrs (_: u: u.openssh.authorizedKeys.keys or [ ]) c.users.users
        // { at-start = c.boot.initrd.network.ssh.authorizedKeys or [ ]; }' |
        jq -r --arg host "$host" 'to_entries[] | .key as $who | .value[] | "\($host) \($who) \(.)"'
    done
  done
}
```

Run it in bash, first in an unchanged clone of ours and then in your copy, each time in the folder of the flake.
The last two lines look at the result:

```bash
login_keys > /tmp/ours       # in the unchanged clone
login_keys > /tmp/yours      # in your copy
cut -d ' ' -f 1,2 /tmp/yours | sort | uniq -c
grep -ohE 'AAAA[A-Za-z0-9+/=]+' /tmp/ours | sort -u | grep -F -f - /tmp/yours | cut -d ' ' -f 1,2
```

- The third line must name each machine of yours, with `root` for each server. Otherwise an evaluation failed.
- The output of the last line must be empty. It names each machine and account that our people can enter.

In an unchanged copy, the last line names every machine.

**The registers agree with the files.**
This needs a builder for `x86_64-linux`, and opens nothing:

```bash
for check in sops-correspondence secret-recipients secret-rotation-registry; do
  nix build ".#checks.x86_64-linux.$check"
done
```

**No key of ours can open a file.**
This works on a Mac too, and writes a page that says which key opens what:

```bash
just secrets keys      # writes logs/keys.md
```

It stops and names the file when a key that is not in your `readerKeys` can open one.
So remove our entries there first, or it finds nothing wrong.

**Each of the three keys works.**
Run this once with each YubiKey plugged in, on the workstation where it is registered:

```bash
with-root-key --alone sops decrypt secrets/test.yaml >/dev/null && echo ok
```

Then do the same with [the recovery key](/development/operations/when-something-is-down/#the-recovery-key).
A key that you have never tried is one that you may not have.

**Your release keys count.**
The first value must be empty, and the second is the number of your release keys:

```bash
nix eval --json .#lib.fleetConvergence --apply 'c: [ c.problems (builtins.length c.signers) ]'
```

**Each home key works.**
The person runs this on their own computer:

```bash
sops decrypt secrets/home-manager/users/<user>/secrets.yaml >/dev/null && echo ok
```

## Releases on your own platform

A machine accepts the release keys of the configuration that it runs.
So a machine installed from your copy accepts yours from its first day.
How keys are added, replaced and removed later is in [Change the release keys](/development/operations/releasing/#change-the-release-keys).

The keys alone do not make a release possible:

- `just release` offers only commits that stand on the branch `deploy-proposed`. Our build service writes it after each merge.
- In a folder of a larger repository, `just release` calls `just member release vanixiets` at the top of that repository.
- `just host update-ask` refuses in a repository that has the flake at its top, because ours there is unchecked.
- `just host update-ask` also refuses a release that does not contain the commit in `modules/lib/secret-rotation/activation-floor.nix`.

So neither arrangement of the repository has both commands without a change: a repository of its own lacks the second, a folder the first.
Set `commit` in `activation-floor.nix` to your commit that replaced all keys, once it is on your `main`.

## Not described yet

These steps are needed and have no instructions here:

- generating the first values with an empty `vars/`;
- removing our people, machines and domains from all the other files that name them;
- setting up the build service, its GitHub App, the branches `deploy` and `deploy-proposed`, and the rules that protect them;
- making `just release` and `just host update-ask` work in a repository other than ours.

Until releases work, you change each machine by hand.

On a Mac, `just activate` does it.
**The first activation removes programs and settings** that the configuration does not list, so read [Before the first activation](/guides/getting-started/#before-the-first-activation) first.

A server is first installed with `clan machines install`, which wipes all its disks; [Host onboarding](/guides/host-onboarding/) describes it.
Later it is changed in this form, if `updateHosts` names it:

```bash
with-root-key --alone clan machines update <hostname> --flake "$PWD" --target-host root@<name>
```

`<name>` is a name from your SSH settings, with the server's address and its known key.
With a bare address, SSH could not tell whether it is your server.

## What you have at the end

- After step 5: two root keys, a recovery key and two release keys, and a home key for each account.
- A configuration that names your keys, people and machines, as far as you replaced ours.
- **Not yet**: secrets of your own, a machine installed with them, and releases.
