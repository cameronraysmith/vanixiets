---
title: Secrets management
description: The two sops trees, the keys that read them, and the procedures that maintain them
sidebar:
  order: 7
---

This guide describes how secrets are arranged in this repository and gives the procedures that maintain them.
For a learning-oriented walkthrough, see the [Secrets Setup Tutorial](/tutorials/secrets-setup/); for how clan composes the machine side, see [Clan Integration](/concepts/clan-integration#secrets-management).

## Architecture

vanixiets keeps secrets in two sops trees.
The two YubiKey root keys and the recovery key read every file of both; every other key reads only the files of the machine, home or cluster it serves, and every reader is post-quantum.

**Clan's store** (`sops/` and `vars/`) holds the root and recovery keys, machine keys and generated secrets.

- **Root and recovery keys:** `sops/users/root/key.json` lists the two YubiKey root keys and `sops/users/recovery/key.json` the post-quantum recovery key. Both users are members of the sops group `custodians`, which every clan secret names and which is every machine's `clan.core.sops.defaultGroups`, so both keys read every secret and var clan stores. The root keys need the YubiKey, its PIN and a touch. The recovery key is an item in crs58's Bitwarden vault and needs neither, so the vault alone opens every secret in both trees, wherever it is synced and unlocked. The vault is on Bitwarden's servers in encrypted form and on every device logged in to it, phones included. The vault alone will still open every secret once the classical keys are retired, and it opens every revision already committed.
- **Machine keys:** `sops/machines/<machine>/key.json` holds each machine's public key, for the six NixOS hosts and for stibnite, rosegold and argentum. Each private key is in `sops/secrets/<machine>-age.key/secret`, encrypted to the root keys and the recovery key and to no other key: the fleet deployer deploys without uploading a key, so it reads none, and `sops-correspondence` fails on a secret that names it. stibnite's machine key is installed with a root key ([Installing a darwin host's machine key](#installing-a-darwin-hosts-machine-key)). The cloud machines that are switched off (electrum, galena, scheelite) are installed the same way. Only the root keys and the recovery key read their machine keys and the OpenTofu credentials, so only the person holding one of those keys can install such a machine (`with-root-key nix run .#terraform`, which runs `clan machines install`). A running machine's key is replaced at a workstation with `replace-keys-and-reencrypt --machine-key <machine> --install-over-ssh <login>@<machine>.sciexp.internal`, fed the machine's installed key over ssh (`pkgs/by-name/reader-reencryption/README.md`). A machine that was running when its key was last replaced holds the earlier identity after the current one, in the stored file and in `/var/lib/sops-nix/key.txt`, so that a rollback to an earlier generation still decrypts.
- **Generated secrets:** `clan vars generate` writes them under `vars/per-machine/<machine>/` and `vars/shared/`, encrypted to the machine, the root keys and the recovery key.
- **On the host:** sops-nix reads the machine key from `/var/lib/sops-nix/key.txt`. Only `clan machines update`, `clan machines install`, `clan vars upload <machine>` and `replace-keys-and-reencrypt --machine-key` write that file; a local activation never does. Darwin hosts are activated locally with `just activate`, so each needs its machine key installed once, and the activation guard enforces it (see [Installing a darwin host's machine key](#installing-a-darwin-hosts-machine-key)).

**The legacy tree** (`.sops.yaml` and `secrets/`) carries the secrets that are not clan vars.

- **Home-manager user secrets:** `secrets/home-manager/users/<user>/secrets.yaml`, set as `sops.defaultSopsFile` by `mkUserContent` (`modules/home/users/lib.nix`).
- **Home keys:** each home decrypts its secrets with its own key, generated in that account on that host.
  - On a Mac: `~/.config/sops/age/keys.txt` (`modules/home/base/sops.nix`).
  - For crs58 on stibnite: `~/.config/sops/age/home.txt`.
- **Bridge keys:** on NixOS, `hm-sops-bridge` delivers crs58's NixOS home key from `secrets/bridge/crs58-age-key.enc`, which is encrypted to the NixOS machine keys, the root keys and the recovery key, so NixOS homes need no hand-placed `keys.txt`. The key was generated straight into that file and exists nowhere else.
- **Operator credentials:** `secrets/shared.yaml` (forge, DNS and cache credentials), read by `just` recipes. Only the root keys and the recovery key can read it.
- **Cluster secrets:** `secrets/clusters/local/`, read by the local k3d cluster's key `&k3d-local`, which a run takes from the person's Bitwarden vault.
- **The `claude-sandbox` profile**, whose key the Claude Code cloud environment supplies in `SOPS_AGE_KEY`.

**Bitwarden** holds the recovery key `&recovery`, the `&k3d-local` identity and the `claude-sandbox` identity. It holds no clan machine key, no home key and no bridge key. The SSH keys whose `ssh-to-age` images were readers before every reader became post-quantum, the earlier operator key's `sops-admin-user-ssh` among them, read no current file. A copy that is kept opens only earlier revisions, and the registry lists each as an `outside:` entry until it is destroyed.

The flake check `checks.x86_64-linux.sops-correspondence` keeps the public keys in agreement. It checks:
- every `.sops.yaml` anchor against the recipient of the `flake.secretRotation.readerKeys` entry it is named after;
- every clan user's `key.json` against the recipients of the entries whose `clanUsers` name it;
- machine anchors against `sops/machines`;
- every file's recipients against its `.sops.yaml` rule;
- a key whose entry declares `reads` against exactly those files.

NixOS hosts also fail evaluation when a bridge key they use is not encrypted to them.
`sops-correspondence` is built on x86_64 Linux, so a Mac without a Linux builder cannot build it; nixbot builds it for every pull request.
`just secrets keys` writes a page of all recorded keys to `logs/keys.md`; it is not committed, because it is derived and would go stale.

## Clan vars

Clan vars holds machine and generated secrets: SSH host keys, keys of the private network, service credentials and certificates.

```bash
# Generate any missing or outdated vars for a machine
clan vars generate <machine>

# Make one generator's vars anew, and those of the generators that depend on it
clan vars generate <machine> --generator <generator>

# Show a public value
clan vars get <machine> openssh/ssh.id_ed25519.pub

# Check that every var exists, is up to date and is encrypted to its current recipients
clan vars check <machine>
```

Servers take a change by a signed release, and by hand with `just host update-ask <hostname>` ([Releasing](/development/operations/releasing/#deploy-by-hand)).

A command that has to decrypt runs under a root key: put `with-root-key --alone` in front of it.
`clan vars generate` needs one for a generator that depends on a secret, such as a certificate on the key of its CA.
If you do not have a root key, ask an administrator to run the command.

Generated secrets are stored encrypted under `vars/`:

```
vars/
├── per-machine/
│   └── cinnabar/
│       ├── openssh/
│       │   ├── ssh.id_ed25519/secret      # private key (encrypted)
│       │   └── ssh.id_ed25519.pub/value   # public key
│       └── tincr-vanixiets/…              # key of the private network
└── shared/…
```

On the host, sops-nix installs them under `/run/secrets/` during activation.

### Where this flake is a folder of a larger repository

There clan evaluates the flake at the top of the larger repository and stops with `attribute 'clanInternals' missing`, also with `--flake .` or a reference with `?dir=`.
Name the folder with `path:` instead, in the folder itself:

```bash
clan vars check <machine> --flake "path:$PWD"
with-root-key --alone clan vars generate <machine> --flake "path:$PWD"
```

- **Use a fresh clone.** `path:` copies the whole folder into the Nix store, ignored files included, and every account on the machine can read the store.
- **Add the new files to git yourself**, those under `vars/` and `sops/`. clan neither adds nor commits them there, with or without `CLAN_NO_COMMIT`.
- **Set `CLAN_DIR` where a command takes no `--flake`**, as `with-root-key` allows none for `clan vars upload`: `export CLAN_DIR="path:$PWD"`.

### Clan in a jj checkout

In a checkout with a `.jj/` directory the dev shell sets `CLAN_NO_COMMIT=1`.
clan then only registers the files it generates, with `git add --intent-to-add`, and jj records them in your current change.
Without the setting clan commits them itself, which moves git's `HEAD` away from the commit that jj works on.
In a plain git clone clan still commits.

## Installing a darwin host's machine key

A darwin host whose machine key exists in the repository (`sops/secrets/<host>-age.key`) needs `/var/lib/sops-nix/key.txt` before its first activation and after any machine-key rotation.
Without it, sops-nix cannot install the host's secrets and activation fails.
Installing it takes a root key or the recovery key, so for your own Mac ask an administrator.

Where this flake is a folder of a larger repository, first run `export CLAN_DIR="path:$PWD"` in that folder of a fresh clone ([why](#where-this-flake-is-a-folder-of-a-larger-repository)).
On stibnite, install it with a root key, from the account that holds one, in a checkout of this repository:

```bash
dir=$(mktemp -d)
with-root-key clan vars upload stibnite --directory "$dir"
sudo install -d -m 700 -o root -g wheel /var/lib/sops-nix
sudo install -m 600 -o root -g wheel "$dir/key.txt" /var/lib/sops-nix/key.txt
rm -rf "$dir"
```

Only the root keys and the recovery key read stibnite's stored machine key, so decrypting it takes a YubiKey and a touch; no key kept in a file on stibnite reads it.
`clan vars upload stibnite` without `--directory` logs in over SSH to stibnite's mesh address, which stibnite cannot reach from itself, and `with-root-key` refuses that form; it allows `--directory`, which writes only `key.txt` into the private temporary directory that the last line removes.

For argentum and rosegold, the hand deploy `just host update-ask <host>` uploads the key before it activates; it needs a root key too, and the fleet deployer uploads no key.

**For a Mac that is not in the private network yet, there is no tried way.**
The hand deploy reaches a Mac only through that network.
So the administrator and the Mac's owner settle the way before the key is generated.
The key never goes by chat or mail in the clear.

`just activate` and `just host darwin <host>` check the key first.
When the file is missing or holds a different key, they stop before activating and print the expected and found public keys with this command; with `--dry` they print the same message and continue.
A key file of two identities passes when the first is the expected post-quantum key; the second is the key it replaced, kept for rollbacks.
The expected keys are in `flake.lib.darwinMachineKeys`.

## Workstation age key

A home's key on a workstation is generated in that account on that workstation and never leaves it: one key per home and host, recorded in `flake.secretRotation.readerKeys` as `<user>-home-<host>` with its custody.
It is generated with `age-keygen -pq`, never derived from an SSH key and never copied to another workstation, and the registry records it before any file names it.
Run these commands in the development shell, whose `age-keygen` knows `-pq`:

```bash
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
( umask 077; age-keygen -pq >> ~/.config/sops/age/keys.txt )
```

`age-keygen` prints the key's public half; record it as [Changing recipients and rotating keys](#changing-recipients-and-rotating-keys) describes.
The command only appends: `keys.txt` may hold identities for other repositories, so never overwrite it.
Check the result: `age-keygen -y ~/.config/sops/age/keys.txt` lists the public half.

### A workstation that holds a root key

An account gains a root key through `rootKey` on its attachment in `modules/lib/host-users.nix`. Its home then has `age-plugin-yubikey`, `with-root-key` and `with-operator-key` (`pkgs/by-name/with-sops-identity/README.md`), and a NixOS host also gets the smart-card service, pcscd, through which the plugin reaches the key.
On a NixOS host, a YubiKey already plugged in when the deploy that adds pcscd lands keeps its old device ownership, so the service cannot open it: the service's log shows `LIBUSB_ERROR_ACCESS`, and `ykman piv info` reports missing permissions at the desktop too.
Re-plug the key, or run `udevadm trigger --action=change` on its device, after that deploy.

## Working with legacy secrets

```bash
# On a Mac that was never activated, tell sops first where your key is
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt

# Edit a user's home secrets (decrypts, opens $EDITOR, re-encrypts)
sops secrets/home-manager/users/<user>/secrets.yaml

# Check decryption without printing values
sops -d secrets/home-manager/users/<user>/secrets.yaml >/dev/null && echo ok

# List key names without decrypting
jaq 'del(.sops) | keys' secrets/home-manager/users/<user>/secrets.yaml
```

Reference a new secret from the user's home module; `mkUserContent` (`modules/home/users/lib.nix`) already points `sops.defaultSopsFile` at the file:

```nix
# modules/home/users/<user>/default.nix, in the module given to mkUserContent
sops.secrets.my-new-secret = { };
# elsewhere: config.sops.secrets.my-new-secret.path
```

The registry needs an entry for the new secret too, `flake.secretRotation.secrets."legacy:<file>#<name>"`, as the other secrets in that file have.

Name another file with a path literal, never `inputs.self + "/secrets/..."`.
A path literal copies only that file into the store, while `inputs.self` makes the secrets manifest depend on the whole repository, so every commit would change every host that carries it.
An assertion on every host and home (`flake.lib.sourceContextObligations`) fails evaluation, naming the option, when a sops file or a home-manager file source references the repository source that way.

Activate a Mac, or a standalone home, with `just activate`; a server takes the change by a [release](/development/operations/releasing/).

## Changing recipients and rotating keys

No tool writes `.sops.yaml` or a host key from the key store or from private material; these are procedures, and the correspondence check confirms the result.
The one tool that writes public halves is `apply-public-halves`, for keys the person's own key-generation commands produced in the same procedure.
It copies each public half into `.sops.yaml`, the `key.json` files and the registry, and refuses a directory that does not hold exactly the keys its plan names.
It also writes the table `reencrypt-all` then follows, one `sops rotate` per file, which replaces the readers and renews the data key together.
Before the result is committed, `compare-reencrypted` opens every file with a reader that stays, given in `REENCRYPTION_RECOVERY_KEY` for that one command, and compares each rotated file with what its version at the parent commit decrypts to.
It prints counts and file names only.

`replace-keys-and-reencrypt` is no general tool for every file: it follows a fixed plan, `plan.json`, from an earlier replacement.
The old keys of that plan open none of the present files (`pkgs/by-name/reader-reencryption/README.md`).

**A machine key:** an administrator replaces it as [Replace a machine key](/development/operations/releasing/#replace-a-machine-key) says.
The command there also writes the new public half into `.sops.yaml`, if the machine has an anchor in it.

**A recipient of the legacy tree** (adding, replacing or removing a person, machine or host key):

A new key also needs an entry `outside:reader-<name>` in `modules/lib/secret-rotation/operator.nix`, without which the check `secret-rotation-registry` fails.
A secrets file that is new skips steps 2 and 3: sops encrypts it to the readers of its rule.

1. Record the key in `flake.secretRotation.readerKeys` (`modules/lib/secret-rotation/`) with its recipient, type, custody and roles, `clanUsers` for each clan user whose `key.json` lists it, and `reads` when it may read only certain files. Name its `.sops.yaml` anchor after the entry, then edit the anchor or the rule.
2. Re-apply the rules: `just secrets update-all-keys`, with a root key or the recovery key in reach, since no other key reads every file.
3. For each file that lost a recipient, renew its data key: `sops rotate --in-place <file>`. `updatekeys` keeps the old data key, so without this a removed recipient could read values written later. Earlier commits stay readable by their recipients of the time; rotate the credential values themselves if that matters.
4. A bridge key is generated straight into its file, to the `secrets/bridge/` rule's recipients, and never derived from an SSH key: `age-keygen -pq 2>bridge.pub | sops --config /dev/null encrypt --age <recipients> --filename-override crs58-age-key.enc --input-type binary --output-type json > bridge.enc`, then move `bridge.enc` onto `secrets/bridge/crs58-age-key.enc` and record the public half in `bridge.pub`. `just secrets provision-bridge-key` derives a classical key from a Bitwarden SSH key and is not used for this.
5. Propose the change; nixbot runs the check `sops-correspondence`. Then release it to the hosts that read the changed files.
6. After replacing a root key or the recovery key, keep the former one until the last off-host copy of Kanidm, of Rauthy and of the keys of Synapse and Gitea made for it has expired, about six months after magnetite's deploy. No re-encryption reaches those copies ([Who can read the copies](/development/operations/postgresql-backup/#who-can-read-the-copies)).

A new NixOS machine that uses the bridge needs its anchor in the `secrets/bridge/` rule and `just secrets update-all-keys` before its configuration evaluates.

## A machine's totum key

totum is a web app in which coding agents put questions to a person and read the answers.
An agent signs in there with an API key, and each machine whose agents use totum has one key of its own.
The machine's generator `totum-key` makes the key and encrypts it for that machine, the root keys and the recovery key, so nobody sees or copies it.
totum only has to learn the key's fingerprint, the SHA-256 of its text, which is public.
The fingerprint begins with `sha256:`, so that nobody mistakes the digits of a key for it.
A person enters it on totum's page "Keys" and confirms with a passkey; until then the key opens nothing.

The mark `totumKey` on an account in `modules/lib/host-users.nix` gives the machine a key, which that account owns.
Its home then has `~/.config/totum/config.json`, in which the program `totum` finds the file of the key under the name "default".
From the release that brings this file, `totum key set` refuses the name "default" in that account.

A key ends at most 90 days after its fingerprint is entered, and `nix run .#secret-rotation-report` lists it as due 76 days after it was made.

The fingerprint determines who can sign in to totum.
A change of its file therefore needs the same care as a change of a login key.

### Replacing the key

Enter the new fingerprint before the merge.
If a release brings a key that totum does not know, every agent on that machine loses access until the fingerprint is entered.

1. Make the new key in a fresh clone ([why](#where-this-flake-is-a-folder-of-a-larger-repository)), on the day on which it is to be merged.

   ```bash
   export CLAN_NO_COMMIT=1
   with-root-key --alone clan vars generate <machine> --flake "path:$PWD" --regenerate --generator totum-key
   git add vars/per-machine/<machine>/totum-key
   ```

   The command writes into `vars/per-machine/<machine>/totum-key/`: the encrypted key to `key/secret`, and the fingerprint to `fingerprint/value`.
   The old key stays on the machine and keeps working.
2. Open a pull request with this folder, and have its reviewers approve the exact commit.

   They confirm three things:
   - The commit changes only the key's folder, with the exceptions named below.
   - Only the machine and the group `custodians` are linked as readers of the key.
   - The fingerprint is `sha256:` and 64 hexadecimal digits.

   The commit of a machine's first key also has the mark and its entry in `holders`.
   It registers `vars:totum-key` for rotation, if that entry does not exist yet.
3. Print the fingerprint from the approved commit, never from a chat, where somebody could have put another one.

   ```bash
   git fetch origin <commit>
   git show <commit>:./vars/per-machine/<machine>/totum-key/fingerprint/value
   ```

   Enter it, including `sha256:`, on the page "Keys" with the permissions of the old key and an end at most 90 days away.
   Confirm with the passkey. Both keys are valid now.

   A key with the permission `answer` can enter answers for the person, except to a question marked `onlyOnPage`, which only the person can answer, on totum's page.
   Before you enter such a key, totum in production has to have this rule.
4. Merge the pull request, and confirm that `main` has the same files. The second command then has an empty output.

   ```bash
   git fetch origin main
   git diff <commit> origin/main -- vars/per-machine/<machine>/totum-key
   ```

5. [Release](/development/operations/releasing/#release) a commit that contains the new key, whenever you like.
6. Once the machine runs the release, run `totum key which` in the account.

   It prints the key's permissions if totum accepts the key.
   If totum refuses the key, the entered fingerprint is not that of the machine's key.
   End the new entry on the page "Keys", and compare the fingerprints before you try again.
7. End the old key on the page "Keys".

If the commit is not merged, end its entry on the page "Keys". Nobody holds the key that fits it.

### Giving another machine a key

Mark the account with `totumKey`, and add the machine to the list `holders` in `modules/checks/totum-key.nix`.
Then follow the steps above; there is no old key to end.
The mark and the key have to reach `main` in the same pull request: without the key, the machine's check and `secret-rotation-registry` fail.

For a machine's first key, you can enter the fingerprint before or after the merge and the release.
The agents there have access once both are done.
Agents that work already are not affected meanwhile, unless somebody had stored a key named "default" by hand in that account.

### A lost or exposed key

End the key on the page "Keys" at once; the machine's agents stop then.
Afterwards make a new one with steps 1 to 6.

## Troubleshooting

**Activation stops with "Machine key check failed":** install the key with the command the message names ([Installing a darwin host's machine key](#installing-a-darwin-hosts-machine-key)), then activate again.

**`sops -d` fails with "could not decrypt data key":** your key is not a recipient of that file. Compare `age-keygen -y ~/.config/sops/age/keys.txt` with the anchors in `.sops.yaml` and the file's `sops.age[].recipient` list; if the anchor is right but the file is stale, run `just secrets update-all-keys` with a root key or the recovery key.

**"no key could be found":** `~/.config/sops/age/keys.txt` is missing; follow [Workstation age key](#workstation-age-key).

**A NixOS host fails evaluation naming a bridge file:** add the host's anchor to the `secrets/bridge/` rule and run `just secrets update-all-keys`.

**Secrets missing on a NixOS host after deploy:** the fleet decrypts system secrets in the `setupSecrets` activation script.
Look for errors of `sops-install-secrets` in the output of the deploy, and run `ls -la /run/secrets/`; for a home, run `systemctl --user status sops-nix`.

## See also

- [Clan Integration](/concepts/clan-integration) - how clan composes machines and their secrets
- [Host Onboarding](/guides/host-onboarding) - platform-specific setup steps
- [Home-Manager Onboarding](/guides/home-manager-onboarding) - user module patterns

## External references

- [sops](https://github.com/getsops/sops) and its [key management](https://getsops.io/docs/usage/key-management/) notes
- [age](https://age-encryption.org/)
- [sops-nix](https://github.com/Mic92/sops-nix)
- [clan vars](https://clan.lol/)
