---
title: User Onboarding
sidebar:
  order: 5
---

This page adds a person to a computer that this configuration manages already, such as a family member's account on a Mac.
It also covers a home directory that is managed alone, without its computer.

For a new Mac, follow [Getting started](/guides/getting-started/) instead.
That page has the complete example of an invented person, Robin, which this page refers to.
For a new server, see [Host onboarding](/guides/host-onboarding/).

## Who does what

- The person makes the home key, in their own account on the computer.
- Any member with access to the repository writes the records and proposes the change.
- Whoever has the `admin` account of a Mac activates it.
- A server takes the change by a release, which the group's owner signs.
- On a NixOS host an administrator with a root key also makes the password and the home key.

Everything under `platform/vanixiets` is copied to the public repository `sciexp/vanixiets` after each merge.
[Add yourself](/guides/getting-started/#add-yourself) lists what anybody can read then, so ask the person first.

## How a person is described

A person is one entry of `flake.users`, in two files:

| File | What it says |
|---|---|
| `modules/home/users/<name>/meta.nix` | `meta`: name, address and public keys. `aggregates`: the sets of programs to take. `systems`: where the home can be built. |
| `modules/home/users/<name>/default.nix` | `contentPrivate`: what only this person has, such as packages, settings and secrets. |

`<name>` is the name of the account.
`modules/home/users/lib.nix` declares every field and its default.
It also puts the parts together as `flake.users.<name>.modules`, the home-manager modules of this home.

A home reaches a computer in one of two ways:

- **Attached to a host** (most common): `modules/lib/host-users.nix` names the account, and the home is activated together with the system.
- **Standalone**: the account activates its home itself, and the system knows nothing of it.

Use one of them for an account, never both.

### Aggregates

An aggregate is a set of programs and settings that serve one purpose.
Two lists in `modules/home/users/lib.nix` cover most people:

| List | Contents |
|---|---|
| `interactiveAggregates` | `core`, `development`, `shell`, `terminal` |
| `defaultAggregates` | these four, and `development-gui`, `development-vcs-personal`, `base-sops`, `agents`, `bioinformatics`, `compute`, `database`, `languages`, `publishing`, `security`, `tools`, `agents-md` |

`base-sops` is what decrypts secrets, so a home without it can have none.
Single aggregates can be added to a list:

```nix
aggregates = config.flake.lib.defaultAggregates ++ [ config.flake.modules.homeManager.herdr ];
```

Others are `ai` and `development-radicle`, which need secrets of their own.
Each aggregate is a directory of the same name in `modules/home/`, and [its README](https://github.com/sciexp/vanixiets/blob/main/modules/home/README.md) explains the rules.

## Add a person to a managed computer

### Step 1: Make the home key

On a Mac, the person logs in to their own account and makes the key there, as [Workstation age key](/guides/secrets-management/#workstation-age-key) says.
If the account does not exist yet, create it first in System Settings, under Users & Groups.
The key stays in that account; only its public half, the line that begins with `age1pq1`, goes into the repository.

On a NixOS host nobody does this on the host: see [A person on a NixOS host](#a-person-on-a-nixos-host).

### Step 2: Write the person's record

Create the two files as [Add yourself](/guides/getting-started/#add-yourself) shows them, and the two entries for the home key.
The key's name is `<name>-home-<hostname>`.
Somebody who has a record already needs only the entries for the new key.

Three fields deserve a decision:

- `loginKeys.current` is the SSH key that may log in to this person's accounts. Without it, no key may.
- `gitEmail` is the address in commits, if it should differ from `email`.
- `systems` lists the kinds of computers: `[ "aarch64-darwin" ]` for a Mac alone. The default adds two for Linux.

Each system makes a home `<name>@<system>`, and its name belongs in `expected` of `home-configurations` in `modules/checks/structure/flake-shape.nix`.
If no host of the system `x86_64-linux` or `aarch64-darwin` has the person, a check `home-manager-<name>` builds the home.
That check needs a line under the same system in `modules/checks/home.nix`, such as `home-manager-robin.class = "small";`.

### Step 3: Attach the person to the computer

Name the account once, in `modules/lib/host-users.nix`:

```nix
# in config.flake.fleet.hosts
<hostname>.users.robin = {
  uid = 502;
  overrides.deploysWithoutScreenSession = true;
};
```

- `uid` is for a Mac only, and required there: the number that `id -u robin` prints on that Mac.
- `primary = true` marks the person to whom the computer belongs.
- `admin = true` belongs to exactly one account of a Mac, which then uses `sudo` without a password.
- `overrides` is a home-manager module for this person on this computer only.

`deploysWithoutScreenSession` is for an account that is not logged in at the screen while another one activates the Mac.
Without it, a background program that needs the screen can make the whole activation fail.

The module `modules/system/home-manager-integration.nix`, which every host imports, makes the home from this line.
It also sets the administrator of a Mac and compares the uids before an activation.
On a NixOS host, the line also brings the person's home key there.

### Step 4: Create the secrets file

Write the rule in `.sops.yaml` and the file `secrets/home-manager/users/<name>/secrets.yaml` as [Create the secrets file](/guides/getting-started/#create-the-secrets-file) shows.
A new file needs only public keys, so anybody can create it.

If the file exists and the person gets a second key, an administrator has to run `just secrets update-all-keys` with a root key.
Each name in the file is declared in `contentPrivate` as `sops.secrets.<secret>`, and registered in `flake.secretRotation.secrets` beside it.
`modules/home/users/raquel/default.nix` shows four.

Do not set `sops.age.keyFile`.
On a NixOS host the module that brings the home key sets this option, and a second value stops the evaluation.

### Step 5: Build and propose

New files count only once git knows them:

```bash
git add .
nix build --accept-flake-config --no-link .#darwinConfigurations.<hostname>.system
```

For a NixOS host, the attribute is `.#nixosConfigurations.<hostname>.config.system.build.toplevel`, which needs a computer that builds for Linux.
Then [submit the change](/guides/getting-started/#submit-the-change); nixbot builds every host and runs the checks.

### Step 6: Activate

Before a Mac's first activation with this configuration, read [Before the first activation](/guides/getting-started/#before-the-first-activation).

On a Mac, its administrator runs this after the merge, in the folder `platform/vanixiets` of `sciexp/orbifold`:

```bash
just activate --main --ask
```

[Update the Mac](/guides/getting-started/#update-the-mac) says what has been checked about that `main`, and what has not.

A Mac that follows releases gets the change with the next release, and so does a NixOS host ([Releasing](/development/operations/releasing/)).

The person then logs in and checks that the secrets are there:

```bash
ls ~/.config/sops-nix/secrets/
```

## A person on a NixOS host

There the account itself, its groups and its password come from a clan instance, one for each person.
Create `modules/clan/inventory/services/users/robin.nix`:

```nix
{ config, ... }:
{
  flake.clan.inventory.instances.user-robin = config.flake.lib.mkUserInstance {
    user = "robin";
    groups = [ "networkmanager" ];
    shellAndKeys = true;
  };

  flake.secretRotation.secrets."vars:user-password-robin" = {
    origin = "generated";
    place = "clan";
    procedure = "reissue-prompt";
    class = "password";
  };
}
```

The instance takes its hosts from the lines in `modules/lib/host-users.nix`.
`shellAndKeys = true` gives the account zsh and the person's login keys.
Each of this person's lines there, for a Mac too, then has `shellAndKeysFromUserService = true;`.
Add the group `wheel` only for somebody who administers the host.
Its members use `sudo` without a password, and their login keys also open the account `root`.

Two steps need an administrator with a root key:

1. Make the password, with `clan vars generate <hostname>` in [a fresh clone](/guides/secrets-management/#where-this-flake-is-a-folder-of-a-larger-repository). All hosts of the person share it.
2. Make the home key as `secrets/bridge/<id>-age-key.enc`, encrypted for the hosts and the root keys, as [step 4 there](/guides/secrets-management/#changing-recipients-and-rotating-keys) says.

Set `meta.sopsAgeKeyId` in the person's record to that `<id>`.
The host then decrypts the key when it starts a new configuration, and the home reads it from `/run/secrets/<id>-age-key`.

## A home without its computer

Use this on a computer that somebody else manages, or to try a home.
The account must exist, and Nix must be installed with flakes.

There is no file to write beyond the person's record: each system in `systems` makes a home.
In a clone, in the account itself:

```bash
nix build --accept-flake-config --no-link '.#homeConfigurations."robin@aarch64-darwin".activationPackage'
just host home robin --ask
```

The second command activates it, and again after each change.
Files such as `~/.zshrc` that are in the way have to be moved first.
This does not touch the Dock and other macOS preferences, which only the homes of a managed Mac set.

## When something fails

### The home is not activated

```bash
ls -la ~/.local/state/nix/profiles/home-manager*
```

The newest link shows when a home was last activated.
If it is old, read the output of the activation: the home comes last, after Homebrew on a Mac.
On NixOS, `systemctl status home-manager-<name>` has the output.

### Secrets are missing

First see whether the key is there and opens the file:

```bash
age-keygen -y ~/.config/sops/age/keys.txt
sops decrypt secrets/home-manager/users/<name>/secrets.yaml >/dev/null && echo ok
```

On a Mac where no activation has succeeded yet, run `export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt` before `sops`.

If the file `keys.txt` is missing, the key is gone.
Make a new one, and have it recorded in place of the old one in the registry, in `.sops.yaml` and in the secrets file.

If both commands work, start the program that decrypts:

```bash
launchctl kickstart -k "user/$(id -u)/org.nix-community.home.sops-nix"   # Mac
systemctl --user restart sops-nix                                        # NixOS
```

On a Mac, decrypted secrets are kept in memory only, and the service `org.nixos.sops-nix-<name>` makes them anew at every start.

### The record is not found

An error such as `attribute 'robin' missing` usually means that git does not know the new files.
Run `git add .` and build again.
Otherwise compare the name in `flake.users.<name>` with the one in `modules/lib/host-users.nix`.

## See also

- [Getting started](/guides/getting-started/) - A new Mac, with the whole example
- [Secrets management](/guides/secrets-management/) - Keys, rules and rotation
- [Deferred module composition](/concepts/deferred-module-composition/) - How modules are put together
