# Add or remove a person

| You want to | Go to |
|---|---|
| give somebody an account on a Mac of ours | [Add a person to a Mac](#add-a-person-to-a-mac) |
| give somebody an account on the servers | [A person on a server](#a-person-on-a-server) |
| let somebody sign in to our sites | [Accounts and sign-in](accounts-and-sign-in.md) |
| set up their own new Mac | [Set up a new Mac](../set-up/set-up-a-new-mac.md), which has all of it in one example |
| manage a home on a computer that is not ours | [A home without its computer](#a-home-without-its-computer) |
| end all of it | [When somebody leaves](#when-somebody-leaves) |

## Who does what

- **The person** makes the home key, in their own account on the computer. It opens their secrets there and never leaves it.
- **Any of us** writes the files and proposes the change.
- **The administrator of a Mac** activates it, and a server takes it with a [release](../configuration/release-to-the-servers.md).
- On a server, **an administrator with a root key** makes the password and the home key.

Everything in the files becomes public, except what is encrypted.
[Add yourself](../set-up/set-up-a-new-mac.md#add-yourself) lists what anybody can read then, so ask the person first.

## How a person is described

- `modules/home/users/<name>/meta.nix`: name, address and public keys; the sets of programs to take (`aggregates`); the kinds of computers (`systems`).
- `modules/home/users/<name>/default.nix`: what only this person has: packages, settings and secrets.
- `modules/lib/host-users.nix`: on which computers the person has an account.
- `secrets/home-manager/users/<name>/secrets.yaml`: the person's secrets, encrypted.

`<name>` is the name of the account.
Most people take the list `config.flake.lib.defaultAggregates`, and can add single sets to it.

## Add a person to a Mac

1. **The home key.** If the account does not exist yet, create it in System Settings, under Users & Groups. The person logs in there and [makes the key](secrets-and-keys.md#the-key-of-a-home). Only its public half, which begins with `age1pq1`, goes into the repository.
2. **The record.** Write `meta.nix` and `default.nix` as in [Add yourself](../set-up/set-up-a-new-mac.md#add-yourself), and the two entries for the home key, `<name>-home-<hostname>`. Somebody who has a record already needs only the entries for the new key. `loginKeys.current` is the SSH key that may log in to this person's accounts; without it, none may.
3. **The account on the computer**, in `modules/lib/host-users.nix`:

   ```nix
   <hostname>.users.robin = {
     uid = 502;
     overrides.deploysWithoutScreenSession = true;
   };
   ```

   `uid` is the number that `id -u robin` prints on that Mac.
   `deploysWithoutScreenSession` is for somebody who is not logged in at the screen while another person activates the Mac. Without it, a program that needs the screen can make the whole activation fail.
   `primary = true` marks the owner of the Mac, and `admin = true` exactly one account, which then uses `sudo` without a password.
4. **The secrets file**, as in [Create the secrets file](../set-up/set-up-a-new-mac.md#create-the-secrets-file). A new file needs only public keys, so anybody can create it. If the file exists and gets a second key, an administrator runs `just secrets update-all-keys` with a root key.
5. **Build it and propose it:**

   ```bash
   git add .
   nix build --no-link .#darwinConfigurations.<hostname>.system
   ```

   Then [submit the change](../set-up/set-up-a-new-mac.md#submit-the-change).
6. **Activate the Mac** once the change is merged: its administrator [updates it](../set-up/set-up-a-new-mac.md#update-the-mac). A Mac that follows releases gets it with the next one.

The person logs in and looks whether the secrets are there: `ls ~/.config/sops-nix/secrets/`.

A check that names a list, such as `expected` in `modules/checks/structure/flake-shape.nix`, fails until the new home stands there too; its text says what is missing.

## A person on a server

The account, its groups and its password come from a file of their own, `modules/clan/inventory/services/users/<name>.nix`.
Copy `cameron.nix` there and adapt it.

- It takes its servers from the lines in `modules/lib/host-users.nix`.
- `shellAndKeys = true` gives the account its shell and the person's login keys. Each of this person's lines in `host-users.nix`, for a Mac too, then has `shellAndKeysFromUserService = true;`.
- Add the group `wheel` only for an administrator. Its members use `sudo` without a password, and their login keys also open the account `root`.

Then an administrator with a root key does two things, in [a fresh clone](secrets-and-keys.md#in-a-fresh-clone):

1. Make the password with `clan vars generate <hostname>`. All servers of the person share it.
2. [Make the home key](secrets-and-keys.md#change-who-can-read-a-file) as `secrets/bridge/<id>-age-key.enc`, and write `sopsAgeKeyId = "<id>";` in the person's record. The server brings the key into the home by itself.

## A home without its computer

Here the person's home is managed, and the computer is not.
The account must exist, and Nix must be installed.
The record is enough; in a clone, in the account itself:

```bash
just host home robin --ask
```

Run it again after each change.
Files that are in the way, such as `~/.zshrc`, have to be moved first.

## When somebody leaves

Settle the day with the person, and what they take with them: their documents, and what they wrote in our apps.
If it has to go at once, or you do not trust the computer, begin with [A computer is lost or stolen](../when-something-is-down/a-computer-is-lost-or-stolen.md).

**If the person has an account on a server, release on the day itself too.**
Their login key opens that account until every server runs the release that removes it, and for a member of `wheel` it also opens `root`.

**On the day itself**, and none of this waits for a release:

1. **Sites with Kanidm.** An administrator [closes the account](../when-something-is-down/a-computer-is-lost-or-stolen.md#close-a-persons-accounts-for-now). Ask the person to sign out of Matrix and Omnigent on all devices, because an open sign-in there lasts longer.
2. **ironstar and totum.** Press "Take" at each right on the page "Who may do what", and then delete the account in Rauthy, under Users. That ends their API keys in totum too.
3. **Gitea.** Its administrator closes the account there.
4. **GitHub.** Take away the right to push to the repository, and to the others in which the person could write.
5. **Commits.** If a check of yours compares signatures with a list of keys, delete the person's line there, and merge that.
6. **The tailnet.** [Remove their devices](../set-up/private-network-and-tailnet.md#remove-a-member).
7. **Accounts at providers**, such as Cloudflare, Hetzner or Modal, and what you share with the person in the password manager.

**In one change for the repository**, with a release:

1. Delete the person's lines in `modules/lib/host-users.nix`, and the file in `modules/clan/inventory/services/users/`, if there is one.
2. Their own Mac goes as in [Take a Mac out](../set-up/set-up-a-new-mac.md#take-a-mac-out).
3. Delete `modules/home/users/<name>/`, the secrets file, its rule in `.sops.yaml`, and the entries for their keys in `modules/lib/secret-rotation/`. Nix names every place that still asks for the person.
4. If they had a token for OmniGraph, [take it back](../computers/omnigraph.md#access-for-people).

Propose it, [release it](../configuration/release-to-the-servers.md#release), and activate the Macs on which the person had an account.

**Then replace what they knew.**
Removing a key does not close what it could open before, because the old versions stay in git.
So give new values to the secrets in every file that one of their keys could read, and to passwords that you told them.

What stays:

- On a server, the account is gone after the release, and the folder in `/home` stays. Hand over or delete it.
- On a Mac, the account and its folder stay. Delete them in System Settings.
- The commits stay public, with the name and address in them.
- The nightly copies keep a deleted account for up to about six months. After a restore it can be back, so delete it again.

Delete the account in Kanidm once nobody needs it any more:

```bash
nix develop -c kanidm person delete <user> --name idm_admin
```

## When something fails

### The home is not activated

`ls -la ~/.local/state/nix/profiles/home-manager*` shows when a home was last activated.
If that is long ago, read the output of the activation: the home comes last.
On a server, `systemctl status home-manager-<name>` has it.

### The person's secrets are missing

See whether the key is there and opens the file:

```bash
age-keygen -y ~/.config/sops/age/keys.txt
sops decrypt secrets/home-manager/users/<name>/secrets.yaml >/dev/null && echo ok
```

If both work, start the program that decrypts:

```bash
launchctl kickstart -k "user/$(id -u)/org.nix-community.home.sops-nix"   # Mac
systemctl --user restart sops-nix                                        # server
```

If `keys.txt` is missing, the key is gone: make a new one, and put it in place of the old one in the repository.

### The record is not found

`attribute 'robin' missing` usually means that git does not know the new files.
Run `git add .` and build again.
