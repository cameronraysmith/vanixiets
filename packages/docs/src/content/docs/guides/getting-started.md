---
title: Getting started
description: Set up a new Apple silicon Mac with this configuration, from Apple's command line tools to the first activation
sidebar:
  order: 3
---

This page takes a member of the group from a new Mac with Apple silicon to one that this configuration manages.
You need to know a little Nix, and nothing about the other machines.
All files to write are shown for an invented person, Robin Example, and an invented Mac, `example-mac`.

- A member works in the private repository `sciexp/orbifold`, where this configuration is the folder `platform/vanixiets`.
- If you can see only the public repository `sciexp/vanixiets`, read [With only the public repository](#with-only-the-public-repository) instead.
- To add a person to a machine that is managed already, see [User onboarding](/guides/home-manager-onboarding/).
- For a server, see [Host onboarding](/guides/host-onboarding/).

Nobody has yet followed the whole page on a new Mac.
The single steps were checked against the programs they use.
If a step fails, tell the administrator what you saw, so that the page can be corrected.

:::tip[Another subject]
[Reading paths](/guides/reading-paths/) has lists of pages for other subjects, such as services or the design.
:::

:::caution[Your work here becomes public]
`sciexp/orbifold` is private, but after each merge a program copies `platform/vanixiets` to the public repository `sciexp/vanixiets`.
What you write there can be read by anybody within minutes, and nobody can take it back.
[Add yourself](#add-yourself) lists what that is.
:::

## What managing a Mac changes

Decide first whether you want this on the computer.
The first activation makes all changes of this table, for everybody who uses the Mac.

| Subject | After the activation |
|---|---|
| Homebrew | It installs the apps, fonts and packages of the configuration, about 45 apps and 15 fonts, and uninstalls all others that it had installed. |
| Accounts | The accounts named for this Mac exist, with zsh as their shell. Other accounts are left alone: they log in at the screen as before, but not over SSH. |
| `sudo` | The account marked `admin` uses it without a password. |
| Nix | Programs of every macOS administrator can become root through Nix. |
| Remote Login | It is on, on every network, and accepts SSH keys only, never a password. |
| DNS | All questions go encrypted to Quad9 and Cloudflare. Login pages of hotels, and internal names of an institute, then need [a pause](#pause-the-encrypted-dns). |
| macOS | It no longer installs its updates by itself, guests cannot log in, and the time zone is New York. |
| Keyboard and energy | Caps Lock is Escape. The Mac does not sleep on mains power. |
| Your account | The Dock, the appearance, the scroll direction and many other preferences are set. |
| Your files | Existing files such as `~/.zshrc` are replaced. The old one is kept in the same place, with the ending `.before-home-manager`. |

### What others can see or do

With the example on this page, as it stands:

- **Nobody else can log in.** SSH accepts only keys from the records of this Mac's people. Robin's record has none.
- **The Mac reports nothing** to the group's servers, and no server changes it.
- **The group's root keys open your secrets file**, and so does its recovery key. The repository's owner holds them.

Two later steps change this, and each needs your agreement:

- **[The private network](#join-the-private-network)**: its other members can then reach the Mac.
- **[Releases](#follow-releases)**: they change your Mac without asking again, and the group's owner can log in as its administrator.

A third switch is `collect` in `modules/lib/observability-hosts.nix`, which the example sets to `false`.
With `true`, a Mac in the private network sends measurements to our server: memory, disk, the state of background services, and the names of large programs.
It also sends a line for each activation, and posts failures of its services to a channel that every member can read.

## Prerequisites

Before you begin, ensure you have:

- A Mac with Apple silicon, and an account on it that System Settings calls an administrator
- The Mac's own desktop for the first activation, where SSH is not enough: macOS may ask for a permission there
- FileVault switched on, because the keys that you make here are files in your home directory
- A sign-in at the App Store, because four of the apps come from there
- An account at GitHub, and a connection to the internet

### What to ask an administrator for

On this page, "the administrator" is the owner of the repository `sciexp/orbifold`, who also holds the root keys.
An administrator of the Mac is something else: an account with that right in macOS, which is yours.

| When | Ask for | Send |
|---|---|---|
| before you begin | the right to push to `sciexp/orbifold` | your GitHub name |
| before you [submit the change](#submit-the-change) | an entry in the list of keys that may sign commits | your public signing key and your commit address |
| later, if you want it | a place in the [private network](#join-the-private-network) | the name of the Mac and its host key |
| later, if you want it | [releases](#follow-releases) | your agreement to what they allow |

Everything else up to the working Mac you can do alone.

## Set up the Mac

Run the commands in the app Terminal.
In every block put your own values, in this order: `robin@example.org`, `robin-example` (the name at GitHub), `Robin Example`, `example-mac`, and last `robin`.
Where a command has `<hostname>`, put the name of your Mac.

### Install the command line tools and Homebrew

Apple's command line tools bring `git`:

```bash
xcode-select --install
```

A window opens; wait until the installation has finished.
Then install [Homebrew](https://brew.sh), which the configuration needs for its apps:

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
eval "$(/opt/homebrew/bin/brew shellenv)"
```

Do not install apps with it yet: the first activation removes those that the configuration does not list.

### Clone the repository

`gh`, the program of GitHub, signs you in.
Choose HTTPS when it asks for the protocol, and yes when it offers to authenticate Git.

```bash
brew install gh
gh auth login
mkdir -p ~/projects && cd ~/projects
gh repo clone sciexp/orbifold
cd orbifold/platform/vanixiets
```

The first activation uninstalls Homebrew's `gh` and brings its own, which keeps your sign-in.

### Install Nix and direnv

```bash
bash scripts/bootstrap.sh
```

The script says what it will change, asks for your yes, and asks for your password.
Two more questions follow:

- **"Trust the accounts that may use sudo?"** Answer yes, or Nix ignores this project's caches and builds for hours.
- **"Install direnv?"** Answer yes: direnv starts the development shell, which has the tools for the next steps.

With the second yes, the script also adds the line to `~/.zshrc` that direnv needs.

With the first yes, any program that an administrator of this Mac runs can become root through Nix.
The activated configuration allows the same.

Nix keeps everything on a disk volume of its own, `/nix`, which FileVault does not protect.
So never put a secret there.

Open a new terminal, and allow the two development shells, that of the repository and that of this folder:

```bash
cd ~/projects/orbifold && direnv allow
cd platform/vanixiets && direnv allow
```

The first start downloads a lot.
The shell is active when this prints three paths in `/nix/store`:

```bash
command -v just sops age-keygen
```

If it does not, run `nix develop --accept-flake-config`, which starts the same shell without direnv.
Then check the installation:

```bash
make verify
```

It ends with "All verification checks passed!".
All further commands run in `~/projects/orbifold/platform/vanixiets`, unless the text says otherwise.

### Make your home key

Your home directory has secrets, which the repository holds encrypted.
Your home key opens them on this Mac only: it is made here, never leaves the Mac, and is never derived from an SSH key.

```bash
mkdir -p ~/.config/sops/age && chmod 700 ~/.config/sops/age
[ -e ~/.config/sops/age/keys.txt ] || ( umask 077; age-keygen -pq > ~/.config/sops/age/keys.txt )
age-keygen -y ~/.config/sops/age/keys.txt
```

One key is enough: run again, the second line leaves an existing key alone.
The last command prints the public half, one long line that begins with `age1pq1`.
It is written `age1pq1…` below: paste the whole line there.
Show nobody the file `keys.txt` itself.

### Add yourself

`id -un` prints the name of your account, which is the name to use for `robin`.

:::caution[All of this becomes public]
After the merge anybody can read:

- your name, your address, your name at GitHub and the name of your account;
- the Mac's name, description and memory, the number of your account on it, and its apps;
- your encrypted secrets file, with the names of the secrets in clear;
- the commit, with its message, your name and your address.

For `email` you may take the address `<number>+<name>@users.noreply.github.com` that GitHub gives you.
Choose a name and a description for the Mac that do not say whose it is.
:::

Create `modules/home/users/robin/meta.nix`:

```nix
{ config, ... }:
{
  flake.users.robin = {
    aggregates = config.flake.lib.defaultAggregates;
    systems = [ "aarch64-darwin" ];
    meta = {
      fullname = "Robin Example";
      email = "robin@example.org";
      githubUser = "robin-example";
      # Null until an administrator generates this key.
      signingKey = null;
    };
  };
}
```

`defaultAggregates` is the set of programs and settings that most people take.

Create `modules/home/users/robin/default.nix`, which names the secrets of your home.
`first-secret` is a harmless text with which you see that your key works:

```nix
{ config, ... }:
{
  flake.users.robin.contentPrivate = config.flake.lib.mkUserContent "robin" {
    sops.secrets.first-secret = { };
  };

  flake.secretRotation.secrets."legacy:secrets/home-manager/users/robin/secrets.yaml#first-secret" = {
    origin = "generated";
    class = "fixture";
  };
}
```

The last entry registers the secret, which each later one needs too.
`legacy:` marks a file under `secrets/`, and the class `fixture` a value that protects nothing.

Record the public half of your home key in `modules/lib/secret-rotation/operator.nix`.
In `flake.secretRotation.readerKeys`, add:

```nix
    robin-home-example-mac = {
      recipient = "age1pq1…";
      type = "mlkem768-x25519";
      custody = [ "file" ];
      holder = "robin";
      roles = [ "home" ];
    };
```

In the same file, beside the other lines that begin with `"outside:reader-`, add:

```nix
      "outside:reader-robin-home-example-mac" = reader "workstation" "robin-home-example-mac";
```

### Add the Mac

The name is free to choose, from letters, digits and hyphens.
If an administrator gives you the reserved name `blackphos`, its lines exist already: change them instead of adding new ones.

Look up two values for the record, the number of your account and the memory in GiB:

```bash
id -u
echo $(( $(sysctl -n hw.memsize) / 1073741824 ))
```

Add the Mac's record in `modules/lib/hosts.nix`, in `config.flake.fleet.hosts`, with your number for `memory`:

```nix
    example-mac = {
      system = "aarch64-darwin";
      endpoints = [ ];
      meshCrypto = "pq";
      deployUser = "robin";
      services = [ ];
      memory = 16;
      nixClassic = false;
      stateVersion = 4;
      tags = [
        "darwin"
        "workstation"
        "laptop"
        "fleet"
      ];
      description = "Laptop";
    };
```

Keep the other values as they are:

- `deployUser` names the account through which an administrator could deploy. It lets nobody in by itself.
- `tags` are groups by which services choose computers. `fleet` marks a computer of ours, and lets nobody control it.
- `meshCrypto` is the kind of encryption in the private network.
- `nixClassic` would replace the command `nix` by an experimental one.
- `stateVersion` fixes which defaults of nix-darwin apply. All our Macs have 4, and nobody raises it.

Attach your account to it in `modules/lib/host-users.nix`, in `config.flake.fleet.hosts`, with your number for `uid`.
Only accounts named here are set up, and only they can be reached over SSH:

```nix
    example-mac.users.robin = {
      primary = true;
      admin = true;
      uid = 501;
    };
```

Create `modules/machines/darwin/example-mac/default.nix`, the file for what only this Mac has:

```nix
{ config, ... }:
{
  flake.modules.darwin."machines/darwin/example-mac" = {
    imports = [ config.flake.modules.darwin.darwin-workstation ];

    networking.hostName = "example-mac";

    environment.etc."nix/nix.conf".knownSha256Hashes = [
      "0000000000000000000000000000000000000000000000000000000000000000"
    ];
  };
}
```

The zeros are replaced in [the next step](#record-the-hash-of-nixconf).
Six more files need a line about the Mac, and checks fail until it is there.
Five of them take one line, or two:

| File | Where | Line to add |
|---|---|---|
| `modules/home/core/ssh.nix` | `logins` | `example-mac.User = "robin";` |
| `modules/lib/commit-signing.nix` | the list `commitSigningLegacyMachines` | `"example-mac"` |
| `modules/lib/fleet-deployer.nix` | the list `excluded` | `"example-mac"` |
| `modules/checks/structure/flake-shape.nix` | `expected` of `fleet-pin` | `example-mac = "darwin";` |
| `modules/checks/structure/flake-shape.nix` | `expected` of `home-configurations`, in alphabetical order | `"robin@aarch64-darwin"` |
| `modules/checks/machines.nix` | `aarch64-darwin` | `darwin-example-mac = { class = "medium"; measured = false; };` |

`commitSigningLegacyMachines` lists the Macs that have no keys of their own in the repository yet.
`excluded` lists the computers to which no server deploys.

The sixth file is `modules/lib/observability-hosts.nix`, where the Mac stands beside `blackphos`:

```nix
      example-mac = agent [ ] // {
        collect = false;
        notifiedUnits = [ "otel-envelope" ];
      };
```

`notifiedUnits` has no effect while `collect` is `false`.
[Host lists to update](/guides/host-onboarding/#host-lists-to-update) says what each of these lists is for.

### Record the hash of nix.conf

The Nix installer wrote `/etc/nix/nix.conf`.
The activation replaces that file, and stops if it does not know its content.
Look up the hash:

```bash
shasum -a 256 /etc/nix/nix.conf
```

Put the 64 characters in the place of the zeros in `modules/machines/darwin/example-mac/default.nix`.
The hash belongs to this one Mac, so never copy it from another host's file.

### Create the secrets file

A rule says which keys open your file.
Add two pieces to `.sops.yaml`, the first under `keys:`, beside the other home keys:

```yaml
  - &robin-home-example-mac age1pq1…
```

The second goes under `creation_rules:`, above the rule marked `# Fallback`, because the first rule that fits counts:

```yaml
  - path_regex: secrets/home-manager/users/robin/.*\.yaml$
    key_groups:
      - age:
        - *root-stibnite-32720546
        - *root-pyrite-32720759
        - *recovery
        - *robin-home-example-mac
```

The first three are the group's root keys and its recovery key, which the rules of the other people name too.
Create the file and encrypt it.
This needs only public keys, so no administrator:

```bash
mkdir -p secrets/home-manager/users/robin
echo 'first-secret: it works' > secrets/home-manager/users/robin/secrets.yaml
sops encrypt --in-place secrets/home-manager/users/robin/secrets.yaml
export SOPS_AGE_KEY_FILE=~/.config/sops/age/keys.txt
sops decrypt secrets/home-manager/users/robin/secrets.yaml
```

The last command prints `first-secret: it works`.
The line before it tells `sops` where your key is, for this terminal.
On a Mac, `sops` looks in another folder until the first activation has set `XDG_CONFIG_HOME`.

A real secret never goes through `echo`: `sops <file>` opens the encrypted file in an editor.
[Secrets management](/guides/secrets-management/) says how to add one.

### Build the configuration

Nix sees only files that git knows, so add the new ones first:

```bash
git add .
nix build --accept-flake-config --no-link .#darwinConfigurations.<hostname>.system
```

This changes nothing on the Mac.
Most parts are downloaded, so the time depends on your connection.
A success ends at the prompt without a message, and `echo $?` right after it prints `0`.
If it fails, the last lines name the option or the file, such as a uid that is missing.
[Handling broken packages](/guides/handling-broken-packages/) helps when a package does not build.

### Before the first activation

Activation changes the whole computer, not only this folder.
On a Mac:

- **Homebrew uninstalls each app and package that is not in the configuration.**
- Homebrew installs every app, font and package that the configuration lists.
- The accounts that the configuration names for this host are set up.
- The account marked `admin` in `modules/lib/host-users.nix` may then use `sudo` without a password.

**Back up the Mac first**, with Time Machine or by copying your files to another disk.
The first activation cannot be undone with one command, because there is no earlier configuration to go back to.
The way back is [Take a Mac out](#take-a-mac-out).
It brings back neither programs that Homebrew uninstalled nor your earlier preferences.

What happens to an app depends on how it was installed:

- **With Homebrew:** it goes, unless the configuration lists it.
- **From the App Store:** Homebrew also tries to remove it, unless the configuration lists it.
- **From a website:** it is left alone, unless the configuration lists the same app.

On one of our Macs an unlisted app of the App Store is still there, so do not count on either outcome.
Where the configuration lists an app that you installed from a website, Homebrew takes over the one that is there.
It stops the activation if the version differs: delete the app then, and run the activation again.

`--ask` does not show what Homebrew will uninstall, so compare the two lists yourself.
Homebrew's list shortens the name of a cask from a tap: `hewigovens/tap/jayjay` in the configuration is `jayjay` there.

```bash
brew leaves && brew list --cask
nix eval --json .#darwinConfigurations.<hostname>.config.homebrew --apply 'h: map (x: x.name) (h.casks ++ h.brews)'
```

To keep a program, add it to `custom.homebrew.additionalCasks` or `custom.homebrew.additionalBrews` in the host's file, `modules/machines/darwin/<hostname>/default.nix`.
For an app of the App Store, the option is `custom.homebrew.additionalMasApps`, with the app's name and its number there.

:::caution[Activate only a configuration written for your own computer]
The hosts in this repository are our machines.
The reserved name blackphos has no machine, but it still names the accounts of two of us: replace them in `modules/lib/host-users.nix` before you use it.

Robots merge into `main` of the public repository before anybody has judged a commit.
In a clone of `sciexp/vanixiets`, read the commit that you activate, and never use `--main` or `--rev main`.
If you have access to `sciexp/orbifold`, work in its folder `platform/vanixiets` instead.
There `--main` is the usual way; [Update the Mac](#update-the-mac) says what has been checked on that `main`.
:::

### Activate for the first time

Save your work, and run this in Terminal at the Mac's own desktop:

```bash
just host darwin <hostname> --ask
```

Name the host this first time.
The shorter `just activate` looks for a configuration with the Mac's present name, which is another one until now.

The command activates your working copy, uncommitted changes included.
It builds, shows which Nix packages change, and waits for your yes.
Then it asks for your password, and macOS may ask in a window whether Terminal may administer the computer: allow it.
A success ends at the prompt without a line that begins with `error`; [Check the result](#check-the-result) makes sure.

Each of these messages stops the activation:

| Message | What to do |
|---|---|
| `Unexpected files in /etc`, with `/etc/nix/nix.conf` below it | Compare the [hash](#record-the-hash-of-nixconf) again. |
| `Unexpected files in /etc`, with another file | Look whether you need its content. Then add `.before-nix-darwin` to its name, as the message says. |
| `users cannot be created over SSH` | Run the command in Terminal at the Mac's desktop. |
| `permission denied when trying to create user` or `to update apps` | Run it again and allow Terminal in the window that opens. The message names the place in System Settings. |
| `a recorded account has a uid other than its record` | Write the number that `id -u` prints into `modules/lib/host-users.nix`. |
| an error of `mas` or `brew bundle` | Sign in at the App Store, or remove the cause that Homebrew names. |

If it stops, the parts before that point are done and the others are not.
After each repair run the same command again.
The home directory is set up after Homebrew, so it is not ready before Homebrew has succeeded.

On a Mac without an account at the App Store, such as a virtual one, leave those four apps out.
Write `{ config, lib, ... }:` as the first line of the host's file and `homebrew.masApps = lib.mkForce { };` below `networking.hostName`.
Do not submit this line: a check refuses a Dock that names missing apps.

### Check the result

Open a new terminal and go back to the folder.

```bash
scutil --get LocalHostName                      # <hostname>
readlink /run/current-system                    # a path in /nix/store
cat ~/.config/sops-nix/secrets/first-secret     # it works
dnscrypt-pin-dns --check && echo encrypted      # encrypted
gh auth setup-git                               # git uses the new gh
```

Restart the Mac once, since [a setting for Finder](/guides/host-onboarding/#finder-and-the-nix-store-volume) works only after that.

From now on the name matches, so `just activate --ask` activates the working copy.
If a later activation goes wrong, `sudo darwin-rebuild --rollback` returns to the configuration before it.

### Pause the encrypted DNS

Copy these commands to a note now: behind a login page you cannot open this one.
Where a Wi-Fi shows a login page, hand the questions back to that network, and log in:

```bash
sudo launchctl bootout system/org.nixos.dnscrypt-pin-dns
sudo networksetup -setdnsservers Wi-Fi empty
```

Afterwards, switch the encryption on again:

```bash
sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.dnscrypt-pin-dns.plist
```

Names that only an institute's own network knows are not found while the encryption is on, so the same pause helps there.
A VPN that brings its own name servers keeps them: the configuration changes only Wi-Fi, cable and similar connections.

## Submit the change

Your Mac works without this step.
Submit the change all the same, since otherwise nobody else's change is tested against your configuration.

**No person has to approve it.**
Once you propose the change and the checks pass, it is merged by itself and becomes public.
So step 5 first proposes it with `--hold`, which runs the checks and merges nothing.

1. Make a key that signs your commits, and choose a passphrase when it asks:

   ```bash
   ssh-keygen -t ed25519 -f ~/.ssh/commit-signing -C "robin@example.org commit signing"
   ```

2. Send the administrator `~/.ssh/commit-signing.pub` and your address.

   The administrator calls you, on a number known from before, so that nobody else's key is added in your name.
   Read out the fingerprint that this prints:

   ```bash
   ssh-keygen -lf ~/.ssh/commit-signing.pub
   ```

   This prints your line as soon as your key counts:

   ```bash
   git fetch origin
   git show origin/main:pkgs/by-name/monorepo-tools/allowed_signers | grep -F "$(cut -d ' ' -f 2 ~/.ssh/commit-signing.pub)"
   ```

3. In `platform/vanixiets`, format the files, and generate the pictures of the machines anew, since they include yours:

   ```bash
   nix fmt
   just docs topology-generate
   ```

4. Go to the top of the repository, commit, and bring the commit up to date with `main`:

   ```bash
   cd ~/projects/orbifold
   git config gpg.format ssh
   git config user.signingkey ~/.ssh/commit-signing.pub
   git config commit.gpgsign true
   git config user.name "Robin Example"
   git config user.email robin@example.org
   just commits name
   git switch -c add-example-mac
   git add platform/vanixiets
   git commit -m "feat(vanixiets): add example-mac and its user"
   git fetch origin && git rebase origin/main
   ```

   `just commits name` is needed once in a clone.
   It makes git add a line `Change-Id` to each commit message, by which a commit is found again, and says so.

5. Read what will become public, and have it checked without merging it:

   ```bash
   git log -p origin/main..HEAD
   just commits judge HEAD
   just commits propose HEAD add-example-mac "feat(vanixiets): add example-mac and its user" --hold
   gh pr checks add-example-mac
   ```

   `judge` looks for secrets, missing signatures and forbidden names, and ends with `no problems found` or `REFUSED`.
   `propose` does the same again, opens a pull request and prints its address.
   Repeat the last command until the checks of `nixbot` and `orbifold/commits` have passed; `gitea-mq`, the merge queue, waits for step 6.

   `propose` may send the commit message and a part of the change to a language model, if the program `omp` is set up.

6. When the checks have passed, have it merged:

   ```bash
   just commits propose HEAD add-example-mac "feat(vanixiets): add example-mac and its user"
   ```

To withdraw the change before it is merged, run `gh pr close add-example-mac`.
`gh pr view add-example-mac --json state` then says `CLOSED`; if it says `MERGED`, you were too late.

The checks run at nixbot, the build service, which also builds your Mac's configuration.
Some of them run only on Linux, so your Mac cannot run them itself.
To repair something, add a commit and repeat steps 5 and 6.
In the repository, `docs/about/contributing/landing-a-change.md` explains each refusal.

### Update the Mac

Once your change is merged, this updates the Mac, in `platform/vanixiets`:

```bash
just activate --main --ask
```

It fetches the newest `main` and activates it from a clean copy.
Without `--main` it activates the files as they are in your folder.

On `main` of `sciexp/orbifold`, every change was signed with the key of a known person and searched for secrets.
It has also passed the checks, which build the configurations of our computers; only the owner can push past them.
**It may be that nobody else has read it.**
In the public repository robots merge before anybody has judged a commit, which is why `--main` is wrong there.

`--ask` shows which packages change, and not why.
To read the changes first, run `git fetch origin && git log -p HEAD..origin/main -- .` in the same folder.

## Join the private network

In the private network the group's computers reach each other and the internal services.
You cannot join alone: the servers accept your Mac only with a [release](#follow-releases), and only the owner can sign one.

**Before you agree, know two things:**

- The other members can then reach every port that is open on your Mac, such as that of Remote Login.
- Your home gets a second key for signing commits. Whoever holds a root key could sign with it as you.

The administrator generates that second key.
Its private half is in the repository, encrypted for your Mac, the root keys and the recovery key.
The key that you made under [Submit the change](#submit-the-change) is only on your Mac.

The steps in their order:

1. Send the administrator the Mac's name and the file `/etc/ssh/ssh_host_ed25519_key.pub`.

   The administrator calls you again, and you read out what `ssh-keygen -lf` prints for that file.

2. Settle with the administrator how the [machine key](/guides/secrets-management/#installing-a-darwin-hosts-machine-key) gets to your Mac.

   **There is no tried way yet for a Mac outside the network.** The key never goes by chat or mail in the clear.

3. The administrator generates the Mac's keys in a clone, with [the steps for a new host](/guides/host-onboarding/#generated-steps-in-order).
4. **Before the merge**, the machine key is installed on your Mac in the way that you settled.
5. After the merge, the servers get [a release with the Mac's key](/guides/host-onboarding/#joining-the-private-network).
6. Activate the Mac with `just activate --main --ask`, and look for the others:

   ```bash
   sudo tinc -n vanixiets dump reachable nodes
   ping6 -c 3 cinnabar.sciexp.internal
   ```

Decrypting the machine key takes a root key, which only the administrator has.
If the change is merged before that key is installed, `just activate` stops with "Machine key check failed".
The Mac goes on as it is, and only its updates wait for the administrator.

In the change of step 3, the Mac leaves the list `commitSigningLegacyMachines`, and your record loses the line `signingKey = null;`.
The Mac remains in `excluded` as long as it follows no releases.

Your own signing key stays in use in your clone of `sciexp/orbifold`, where `git config` names it.
The public half of the second one is in `platform/vanixiets/vars/shared/robin-commit-signing-key/key.pub/value`.
To use it in that clone, first have it added to `allowed_signers`, and then run `git config --unset user.signingkey` there.

## Follow releases

A release is a commit that the group's owner has signed with a security key.
A Mac that follows releases takes each one by itself, on mains power, also while you use it.

**Agree to this only if you trust the owner with the whole Mac.**
A release can change anything on it, and you are not asked again.
A check also requires that the Mac's `admin` account accepts the owner's SSH key, which lets the owner log in and become root.
In return the Mac gets updates without your doing, and goes back to the earlier system when one fails its check.

The Mac must be in the private network first.
The administrator then takes it out of `excluded` and follows [Enroll a Mac](/development/operations/releasing/#enroll-a-mac).
Until you decide, nothing changes: you [update the Mac](#update-the-mac) yourself.

## Take a Mac out

These steps are read from the programs that they use, and nobody has yet tried them in this order on one of our Macs.
Back up first, and work at the Mac's desktop, not over SSH.
Do steps 2, 3 and 6 in each account that the configuration manages.

**If the Mac was in the private network, tell the administrator at once.**
The servers accept its key until they have a release without it.
If your signing key was on this Mac, its line in `allowed_signers` goes too.

1. If the Mac follows releases, an administrator first ends that, with the last steps of [Enroll a Mac](/development/operations/releasing/#enroll-a-mac).
2. Find the files of your home that the configuration replaced, and put the earlier ones back:

   ```bash
   find ~ -maxdepth 5 -name '*.before-home-manager' 2>/dev/null
   mv -f ~/.zshrc.before-home-manager ~/.zshrc    # and so for each file in the list
   ```

3. Stop and delete the background programs of your home, which the next step does not know:

   ```bash
   ls ~/Library/LaunchAgents/org.nix-community.home.*.plist
   for file in ~/Library/LaunchAgents/org.nix-community.home.*.plist; do
     name=$(basename "$file" .plist)
     launchctl bootout "gui/$(id -u)/$name" 2>/dev/null || launchctl bootout "user/$(id -u)/$name"
     rm -f "$file"
   done
   ```

   If `ls` finds no such file, skip this step.

4. Remove nix-darwin, the part that manages the system:

   ```bash
   sudo nix run github:nix-darwin/nix-darwin#darwin-uninstaller
   ```

   It removes its services, and puts back the files in `/etc` that it had replaced.
   With them goes the rule for `sudo`, which then asks for your password again.

5. Give every network service its usual DNS again:

   ```bash
   networksetup -listallnetworkservices
   sudo networksetup -setdnsservers Wi-Fi empty    # and once for each other name in the list
   ```

   Without this step no address on the internet resolves, because the local DNS program is gone.

6. Look at your login shell, or Terminal may not open once Nix is gone:

   ```bash
   dscl . -read ~ UserShell
   chsh -s /bin/zsh    # only if the line above does not say /bin/zsh
   ```

   Open a second Terminal window to see that it works.

7. To remove Nix too, run `/nix/nix-installer uninstall`.
   These links in your home are dead afterwards, and can be deleted:

   ```bash
   find ~ -maxdepth 5 -type l -lname '/nix/store/*' 2>/dev/null
   ```

8. Delete the Mac's lines from the repository.
   Without another machine here, delete your record and secrets file as well.

This is left as the configuration set it, and you change it in System Settings:

- Remote Login, which is still on;
- the automatic updates of macOS, which are still off;
- the energy settings, the time zone, the Mac's name, and the preferences of the Dock and Finder.

Apps that Homebrew installed are kept, and so are the accounts.
`/etc/hosts` keeps a marked block with the names of our computers, which you can delete.
A home key that has left the repository still opens the older versions of your secrets file, so replace secrets that matter.

## With only the public repository

The public repository is the real configuration of one group's computers, and no template.
The steps above do not work with it: you can build our hosts, but neither open their secrets nor join their network.
Renaming hosts and people is not enough, because every encrypted file was made for our keys.

To run your own machines with this structure, replace all of this first:

| What | Where | Why |
|---|---|---|
| Root and recovery keys | `.sops.yaml`, `sops/users/`, `modules/lib/secret-rotation/`, `modules/home/security/root-key/` | Only we hold the private halves. |
| Encrypted files | `sops/`, `vars/`, `secrets/` | Nobody else can open them. Delete them and generate or write new ones. |
| People | `modules/home/users/`, `modules/home/users/aliases.nix` | Their SSH keys would be allowed on your machines. |
| Hosts and accounts | `modules/lib/hosts.nix`, `modules/lib/host-users.nix`, `modules/machines/`, and the lists named above | They describe our computers. |
| Roles by name | `modules/lib/fleet-deployer.nix`, `modules/lib/fleet-convergence.nix`, `modules/lib/login-key-floor.nix`, `modules/clan/inventory/services/` | They name our servers and the owner's account. |
| Release keys and source | `steeringKeys` in the owner's record, `source` in `modules/lib/fleet-convergence.nix` | Your machines would follow our releases. |
| Domains and cloud machines | `modules/lib/fleet.nix`, `modules/lib/cloud-machines.nix`, `modules/terranix/` | They are ours, and cost money. |
| Binary cache | `modules/lib/caches.nix`, `flake.nix` | It holds what we build, and whoever trusts it trusts us. |

[Keys for your own fleet](/guides/keys-for-your-own-fleet/) says how to make keys and secrets of your own.
Do not install or activate anything from an unchanged copy, because it lets us in.

Most people gain more by reading single modules and copying them into a configuration of their own.
Start with [Repository structure](/reference/repository-structure/) and [Deferred module composition](/concepts/deferred-module-composition/).
Questions are welcome in the [discussions](https://github.com/sciexp/vanixiets/discussions).
