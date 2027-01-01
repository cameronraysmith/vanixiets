---
title: "Secrets Setup"
description: "Learn how secrets management works in this infrastructure, from age key generation to encrypted secret deployment."
sidebar:
  order: 3
---

:::note
To set up a new Mac, follow [Getting started](/guides/getting-started/): it is the complete way, and has the key and the secrets in their place.
:::

This tutorial teaches you how secrets management works in this infrastructure.
You'll understand the two places secrets live, generate your own age key, and set up user secrets that deploy with your configuration.

## What you will learn

After this tutorial, you will understand:

- How clan vars and the legacy sops tree divide the fleet's secrets
- How age encryption provides the foundation for both
- How your workstation age key is generated and recorded
- How sops-nix delivers your secrets during home-manager activation
- How the repository checks that the public keys it names stay in agreement

## Prerequisites

Before starting, you should have:

- Done Steps 1 to 3 of the [Bootstrap to Activation Tutorial](/tutorials/bootstrap-to-activation), so that you are in the development shell

The machine need not be activated yet: on a new one, make the key and the secrets first, because activation needs them.

## Estimated time

30-45 minutes for initial setup.
Adding new secrets takes 5-10 minutes once you understand the workflow.

## Secrets architecture

### Secret stores and keys

**Clan vars** holds machine and generated secrets on every host, NixOS and darwin alike: SSH host keys, keys of the private network, service credentials and certificates.
Clan generates them (`clan vars generate`) and encrypts them to each machine's own age key, its *machine key*.
A machine reads them with that key from `/var/lib/sops-nix/key.txt`.
On a server, clan installs the key with the system.
A Mac is activated locally with `just activate`, and somebody with a root key installs its key once.

**The legacy sops tree** (`.sops.yaml` and `secrets/`) holds secrets people write by hand, chiefly each user's home-manager secrets in `secrets/home-manager/users/<user>/secrets.yaml`.
Your home decrypts them during home-manager activation with your *home* key in `~/.config/sops/age/keys.txt`, generated in your account on that workstation.
On NixOS, the `hm-sops-bridge` module delivers the home key from an encrypted bridge file instead, so NixOS homes need no hand-placed key.

The two YubiKey root keys and the post-quantum recovery key (`&recovery`, kept in Bitwarden) can each read every file in both trees; no other key can.

### Current implementation status

| Aspect | Darwin (macOS) | NixOS |
|--------|----------------|-------|
| Clan vars | Active; machine key installed once with a root key | Active; machine key installed with the system |
| User secrets | sops-nix, personal key in `~/.config/sops/age/keys.txt` | sops-nix, personal key delivered by `hm-sops-bridge` |
| Deployment | `just activate` (checks the machine key first) | a signed [release](/development/operations/releasing/) |

For the complete architecture reference, see [Clan Integration: Secrets Management](/concepts/clan-integration#secrets-management) and the [Secrets Management Guide](/guides/secrets-management).

## Step 1: Understand age encryption

[Age](https://age-encryption.org/) uses a single key pair: a private key for decryption and a public key for encryption.

In this infrastructure:
- Your **age private key** lives at `~/.config/sops/age/keys.txt` and decrypts your secrets
- Your **age public key** is an anchor in `.sops.yaml`, so sops encrypts your files to it

### Why a key of your own?

Your age key is generated with `age-keygen`, whose fleet version makes post-quantum keys, and is never derived from an SSH key: `ssh-to-age` makes only classical keys.
The repository records its public half in `flake.secretRotation.readerKeys`, so it can check from public data alone that your `.sops.yaml` anchor is the key recorded for you.
Every reader in the repository is such a key; the `ssh-to-age` images that read these files before read no current file.

## Step 2: Generate your age key

```bash
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
( umask 077; age-keygen -pq >> ~/.config/sops/age/keys.txt )   # prints your public key
```

Always append: `keys.txt` may hold identities for other repositories.
On a further workstation, generate another key there in the same way: each workstation's home has its own key, and none is copied ([Workstation age key](/guides/secrets-management#workstation-age-key)).

Verify:

```bash
age-keygen -y ~/.config/sops/age/keys.txt   # lists your public key among any others
ls -la ~/.config/sops/age/keys.txt          # -rw------- (600)
```

## Step 3: Add your key to .sops.yaml

`.sops.yaml` names each public key once, as a YAML anchor, and lists for each path which keys can read it.
A new user's key and rule look like this:

```yaml
keys:
  - &recovery age1pq1…                # the recovery key
  - &yourname-home-thishost age1pq1…  # your key from Step 2

creation_rules:
  - path_regex: secrets/home-manager/users/yourname/.*\.yaml$
    key_groups:
      - age:
        - *root-stibnite-32720546
        - *root-pyrite-32720759
        - *recovery
        - *yourname-home-thishost
```

Every rule lists the two root keys and `*recovery`, with which the file is maintained.
The correspondence check requires every anchor to be named after a `flake.secretRotation.readerKeys` entry (`modules/lib/secret-rotation/`) and to equal its recipient.
So record your key there first, as `<user>-home-<host>`: its recipient, type `mlkem768-x25519`, custody, holder and roles.
In the same folder, `operator.nix` also lists each such key as `outside:reader-<user>-home-<host>`.

nixbot runs the check `sops-correspondence` on your pull request.
It is built on x86_64 Linux, so a Mac without a Linux builder cannot build it.

## Step 4: Create your first secret

```bash
mkdir -p secrets/home-manager/users/yourname
sops secrets/home-manager/users/yourname/secrets.yaml
```

This opens your `$EDITOR` with a new file.
Add secrets in YAML format, save and close; sops encrypts the file to the keys of its matching rule.

```yaml
github-token: <value>
some-api-key: <value>
```

Check it without printing values:

```bash
jaq 'del(.sops) | keys' secrets/home-manager/users/yourname/secrets.yaml   # key names only
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt    # on a Mac that was never activated
sops -d secrets/home-manager/users/yourname/secrets.yaml >/dev/null && echo "decrypts"
```

## Step 5: Integrate secrets with home-manager

Declare the secrets in your user module, `modules/home/users/yourname/default.nix`.
`mkUserContent` points sops-nix at your file, and `modules/home/base/sops.nix` sets the key's location for every home:

```nix
{ config, ... }:
{
  flake.users.yourname.contentPrivate = config.flake.lib.mkUserContent "yourname" (
    { ... }:
    {
      sops.secrets = {
        github-token = { };
        some-api-key = { };
      };
    }
  );
}
```

Each secret also needs an entry in `flake.secretRotation.secrets`, as in `modules/home/users/raquel/default.nix`; without it the check `secret-rotation-registry` fails.

Reference a secret by its decrypted path, `config.sops.secrets.github-token.path`, never by its value.

### Activate and verify

Before the first time, read [what activation changes](/guides/getting-started#before-the-first-activation); then, on a Mac:

```bash
just activate
ls -la ~/.config/sops-nix/secrets/   # one file per secret, mode 0400
```

On a NixOS host your home key is not in your account: it is generated straight into a bridge file encrypted to the host's machine key ([Changing recipients and rotating keys](/guides/secrets-management#changing-recipients-and-rotating-keys)), and you are added to `hm-sops-bridge` for that host.
The host's evaluation fails until the bridge file is encrypted to its machine key.

## What you've learned

- **Clan vars** holds machine and generated secrets on every host, read with the machine key that clan installs
- **The legacy tree** holds hand-written secrets, read with personal keys
- **Your home key** is generated on each workstation and stays there, so each workstation has its own
- **The correspondence check** confirms every public key the repository names against the reader-key registry

## Next steps

1. **Add more secrets** as needed; see [Working with legacy secrets](/guides/secrets-management#working-with-legacy-secrets).
2. **Continue to platform-specific tutorials**:
   - [Darwin Deployment Tutorial](/tutorials/darwin-deployment) for macOS specifics
   - [NixOS Deployment Tutorial](/tutorials/nixos-deployment) for server deployment
3. **Review operational procedures** in the [Secrets Management Guide](/guides/secrets-management) for rotation and troubleshooting.

## Troubleshooting

### "no key could be found"

`~/.config/sops/age/keys.txt` is missing or holds no matching key; repeat Step 2.

### "could not decrypt data key"

Your key is not a recipient of the file:

```bash
age-keygen -y ~/.config/sops/age/keys.txt                         # your public keys
jaq '.sops.age[].recipient' secrets/home-manager/users/yourname/secrets.yaml   # the file's recipients
```

If your anchor is right but the file predates it, ask the person who holds a root key to run `just secrets update-all-keys`.

### Secrets not appearing after activation

```bash
nix eval '.#homeConfigurations."yourname@aarch64-darwin".config.sops.secrets' --apply builtins.attrNames
```

On darwin, also check `launchctl list | grep sops-nix`; see [Troubleshooting](/guides/secrets-management#troubleshooting) for more.
