# Secrets and keys

Passwords, tokens and private keys lie in the repository, encrypted.
Everybody can read the files, and only the keys named in a file open it.

| You want to | Go to |
|---|---|
| add or change a secret of your own | [Your own secrets](#your-own-secrets) |
| replace a password or token of a service | [Secrets of a service](#secrets-of-a-service) |
| make a key for a new home | [The key of a home](#the-key-of-a-home) |
| let another key read a file, or none any more | [Change who can read a file](#change-who-can-read-a-file) |
| give a Mac its machine key | [Installing a darwin host's machine key](#installing-a-darwin-hosts-machine-key) |
| find out why something cannot be opened | [When something cannot be opened](#when-something-cannot-be-opened) |

**If a secret is in the wrong hands**, replace its value where it was issued first, for instance at GitHub, and then here.
To encrypt the file anew is not enough, because the old version stays in git.

## Which key opens what

| Key | Where it is | What it opens |
|---|---|---|
| home key | in one account on one computer | the secrets file of that person |
| machine key | on one computer, `/var/lib/sops-nix/key.txt` | the secrets made for that computer |
| root key | in a security key, with a PIN and a touch; administrators have one | everything |
| recovery key | kept apart | everything |

| Kind of secret | Where | Made with |
|---|---|---|
| of a person: tokens, passwords | `secrets/home-manager/users/<name>/secrets.yaml` | `sops edit` |
| of a computer or a service | `vars/per-machine/<hostname>/`, or `vars/shared/` for several | `clan vars generate` |
| for commands that an administrator runs | `secrets/shared.yaml` | `sops edit`, with a root key |

The public half of every key stands in `.sops.yaml`, in `sops/` and in the list `modules/lib/secret-rotation/`.
The check `sops-correspondence` compares the three, so a key that is missing in one of them stops the change.

## Your own secrets

In the development shell, in the folder of the flake:

```bash
sops edit secrets/home-manager/users/<name>/secrets.yaml
```

It opens the file decrypted in your editor, and encrypts it again when you close it.

For a new secret, add two things in `modules/home/users/<name>/default.nix`, as the other secrets there have them:

- `sops.secrets.<secret> = { };`, which brings it to your computer. `config.sops.secrets.<secret>.path` is the file in which a program finds it.
- an entry in `flake.secretRotation.secrets`, which says what it is and how it is replaced.

After the next activation it is in `~/.config/sops-nix/secrets/`.

Name a file with secrets by a plain path, such as `./secrets.yaml`, and never as `inputs.self + "/…"`: with that, every commit would change every computer.

## Secrets of a service

An administrator with a root key does this, in [a fresh clone](#in-a-fresh-clone).
Each secret has a generator, which makes the value itself or asks for it:

```bash
clan vars check <hostname>
with-root-key --alone clan vars generate <hostname> --flake "path:$PWD" --generator <generator> --regenerate
```

The first command says what is missing or outdated.
**Always name the generator with `--regenerate`:** without it, every secret of the computer is made anew, also those that others share.

Add the new files to git, propose the change, and [release](../configuration/release-to-the-servers.md#release) it.
The service has the new value once the computer runs the release.

`nix run .#secret-rotation-report` lists every secret with its steps, and which ones end soon.
Two are never made anew, because nothing could read the old data then: [the password of the backups](../when-something-is-down/backups-and-restoring.md#never-regenerate-postgresql-backup-restic), and [the key with which Rauthy encrypts](../when-something-is-down/backups-and-restoring.md#restoring-rauthy).

### In a fresh clone

clan commits what it makes by itself, and looks for the configuration at the top of the git repository, even if `flake.nix` is in a folder below.
So give it the path of the folder, in the folder that has `flake.nix`:

```bash
clan vars check <hostname> --flake "path:$PWD"
export CLAN_DIR="path:$PWD"     # for a command that takes no --flake
```

- **Use a clone that you have just made.** `path:` copies the whole folder into the Nix store, where every account of the computer can read it, files included that git ignores.
- **Add the new files to git yourself**, those in `vars/` and `sops/`.

In a clone that is used with jj, the development shell keeps clan from committing by itself.

### The alerter token

With this token our computers post alerts to ntfy.
Make it anew on behalf of cinnabar, which also changes what ntfy accepts:

```bash
with-root-key --alone clan vars generate cinnabar --flake "path:$PWD" --regenerate --generator ntfy-alerter
```

ntfy accepts only the new one as soon as cinnabar runs the release, and a computer posts with it as soon as it runs the release itself.
Alerts in between are posted afterwards, but a notice `FAILED` or `RESOLVED` can be lost.
So look at magnetite afterwards, with `systemctl list-units --failed`.

### Rotating otel-ca

Every computer that sends telemetry has a certificate, signed by our own authority `otel-ca`.
A single one cannot be withdrawn, so after the loss of a computer make the authority and all certificates anew:

```bash
export CLAN_NO_COMMIT=1
with-root-key --alone clan vars generate magnetite --flake "path:$PWD" --regenerate --generator otel-ca
for host in $(ls vars/per-machine/*/otel-cert -d | cut -d / -f 3); do
  with-root-key --alone clan vars generate "$host" --flake "path:$PWD" --regenerate --generator otel-cert
  openssl verify -CAfile vars/shared/otel-ca/ca.crt/value "vars/per-machine/$host/otel-cert/cert.pem/value"
done
```

Each `openssl verify` has to print `OK`.
Propose and release it.
Until a computer and magnetite both run the release, the data waits on that computer.
On each one, this falls to 0 afterwards:

```bash
curl -s http://127.0.0.1:8888/metrics | grep '^otelcol_exporter_queue_size'
```

### A computer's key for totum

Agents on a computer sign in to totum with a key that the computer's generator `totum-key` makes.
Nobody sees it; totum learns only its fingerprint, which a person enters there.
A key ends after at most 90 days.

1. In a fresh clone, make the new key. The old one goes on working.

   ```bash
   export CLAN_NO_COMMIT=1
   with-root-key --alone clan vars generate <hostname> --flake "path:$PWD" --regenerate --generator totum-key
   git add vars/per-machine/<hostname>/totum-key
   ```

2. Propose the change, and have somebody read it: it changes only this folder, and the fingerprint is `sha256:` with 64 digits.
3. Print the fingerprint from the commit that was read, never from a chat, and enter it on totum's page "Keys", with the rights of the old key and an end at most 90 days away:

   ```bash
   git show <commit>:./vars/per-machine/<hostname>/totum-key/fingerprint/value
   ```

4. Merge and [release](../configuration/release-to-the-servers.md#release).
5. In the account on that computer, run `totum key which`. It prints the key's rights once totum accepts it.
6. End the old key on the page "Keys".

Enter the fingerprint before the release, or the agents there lose their access until you have.
A computer gets its first key with the mark `totumKey` on an account in `modules/lib/host-users.nix`, and its name in `holders` in `modules/checks/totum-key.nix`, in the same change.

**If such a key was exposed**, end it on the page "Keys" at once, and then make a new one.

## The key of a home

Each person makes this key in their own account on each computer, in the development shell.
It is never copied to another computer.

```bash
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
( umask 077; age-keygen -pq >> ~/.config/sops/age/keys.txt )
age-keygen -y ~/.config/sops/age/keys.txt
```

The last command prints the public half, which begins with `age1pq1`.
Only this half goes to anybody else, and into the repository under [the next heading](#change-who-can-read-a-file).

### A workstation that holds a root key

`rootKey` on an account in `modules/lib/host-users.nix` gives that home the program `with-root-key`.
Write it before a command that has to decrypt, as in the examples above.
It asks for the PIN, and the security key blinks when it wants a touch.

On a NixOS computer, pull the security key out and put it in again after the release that brings this.

## Change who can read a file

This is for the files in `secrets/`, when a person, a computer or a key comes or goes.

1. Write the key into `flake.secretRotation.readerKeys`, in `modules/lib/secret-rotation/`, and under the same name into `.sops.yaml`, in the rule of the file. For a key that goes, delete both. A new key also needs an entry `outside:reader-<name>` in `modules/lib/secret-rotation/operator.nix`.
2. With a root key, bring the files to the new rules: `just secrets update-all-keys`.
3. For each file that lost a reader, run `sops rotate --in-place <file>`. Otherwise the old key could also open what is written later.
4. Propose the change. After it, give new values to the secrets that the removed key could read.

A new secrets file needs only step 1, because sops encrypts it to the keys of its rule.

**The home key of a person on servers** is made straight into its encrypted file, and brought there by each server:

```bash
age-keygen -pq 2>bridge.pub \
  | sops --config /dev/null encrypt --age <public halves, with commas> --filename-override <id>-age-key.enc \
      --input-type binary --output-type json > bridge.enc
mv bridge.enc secrets/bridge/<id>-age-key.enc
```

The public halves are those of the servers, the root keys and the recovery key, as the rule for `secrets/bridge/` has them.
`bridge.pub` has the new key's public half for step 1.

**The key of a computer** is replaced as in [Replace a machine key](../configuration/release-to-the-servers.md#replace-a-machine-key).

**A root key** opens everything, so after replacing one keep the former for about six months: the older backups are encrypted for the keys of their time. Of those, only the other root key and the recovery key open them too.

## Installing a darwin host's machine key

A Mac whose machine key is in the repository needs it in `/var/lib/sops-nix/key.txt` before its first activation, and again after the key was replaced.
Without it `just activate` stops, and prints which key it expects.

An administrator with a root key installs it.
On a Mac that is in the private network, `just host update-ask <hostname>` brings the key and activates the Mac.

On a Mac on which the administrator has a root key himself, in the folder that has `flake.nix`, in a fresh clone:

```bash
export CLAN_DIR="path:$PWD"
dir=$(mktemp -d)
with-root-key clan vars upload <hostname> --directory "$dir"
sudo install -d -m 700 -o root -g wheel /var/lib/sops-nix
sudo install -m 600 -o root -g wheel "$dir/key.txt" /var/lib/sops-nix/key.txt
rm -rf "$dir"
```

For a Mac that is not in the private network yet, there is no tried way.
Settle it with its owner before the key is made, and never send the key by chat or mail.

## When something cannot be opened

| What you see | Do |
|---|---|
| `Machine key check failed` | [Install the machine key](#installing-a-darwin-hosts-machine-key) |
| `no key could be found` | `~/.config/sops/age/keys.txt` is missing: [make the key](#the-key-of-a-home). On a Mac that was never activated, first run `export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt`. |
| `could not decrypt data key` | Your key is not a reader of this file. Compare `age-keygen -y ~/.config/sops/age/keys.txt` with `.sops.yaml`. If it stands there, an administrator runs `just secrets update-all-keys`. |
| `0 successful groups required, got 0` on a server | The server holds another key than the repository: see below. |
| an evaluation stops and names a file in `secrets/bridge/` | The server's key is missing in the rule for that folder in `.sops.yaml`. |
| a secret is missing on a server | `ls /run/secrets/`, and look in the output of the release for errors of `sops-install-secrets`. |

These two should print the same key:

```bash
jq -r '.[0].publickey' sops/machines/<hostname>/key.json
ssh root@<hostname>.sciexp.internal 'age-keygen -y /var/lib/sops-nix/key.txt' | head -n 1
```

If they differ, find out first which is wrong, and who changed it.
If the repository is right, `just host update-ask <hostname>` installs its key.
If the server is right, register its key, and encrypt its secrets for it without changing them:

```bash
clan secrets machines add --force <hostname> "age1…"
clan vars fix <hostname>
```

Write the same key into `modules/lib/secret-rotation/machines.nix` and, for a server, into `.sops.yaml`.

Which secrets a home expects:

```bash
nix eval '.#homeConfigurations."<name>@<system>".config.sops.secrets' --apply builtins.attrNames
```
