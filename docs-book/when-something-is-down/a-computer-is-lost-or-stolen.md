# A computer is lost or stolen

You see that a computer of ours is gone, or that a stranger had it unlocked.
**Tell an administrator at once, by telephone**, and do not wait to see whether it turns up.
Say which computer it is, when you last had it, and whether it was locked or shut down.

If it was shut down and FileVault was on, nobody can read its files without a password of that Mac.
Do the steps all the same.

| On the computer | What it opens |
|---|---|
| the commit key, and the sign-in of `gh` at GitHub | both together bring a change onto `main`, which no person has to approve |
| passkeys and open sign-ins | the sites of that person |
| its membership in the tailnet | the servers that are in it |
| its key for the private network | every port that the other members have open |
| the login key, if Bitwarden was unlocked | the accounts that accept it, on servers also `root` |
| the home key and the machine key | that person's secrets file, and the secrets made for this computer |

The first six steps do not wait for a release, and the last two do.
Nobody has yet followed them for a real loss.

1. **The person**, on another device:
   - Mark the computer as lost in Apple's Find My, which locks it. Ask an administrator before you erase it there.
   - Change the passwords of GitHub and Bitwarden, and sign out every device at both.
   - At GitHub, a new password does not end the sign-in of `gh`. Under Settings, Applications, revoke GitHub CLI and every app that you do not know.
   - There too, delete the tokens under Developer settings, and the computer's keys under SSH and GPG keys.
   - Sign the coding agents out on all devices, each at its provider.
2. **GitHub**: an administrator takes the account's right to push to the repository away until the person has done all of that.
3. **The commit key**: if a check of yours compares signatures with a list of keys, an administrator deletes its line there and merges that. It counts from then on.
4. **The tailnet**: if the computer was a member, [remove it](../set-up/private-network-and-tailnet.md#remove-a-member) on cinnabar.
5. **Sign-in**: close the person's accounts [as below](#close-a-persons-accounts-for-now).
6. **What is on `main`**: read everything that was merged since the computer was last in safe hands, and take out what none of us knows. Otherwise the next release brings it to every server, under our own signature.
7. **The private network and the login key**: take both out of the configuration, merge and [release](../configuration/release-to-the-servers.md#release).
8. **The secrets**: replace their values, because a key that was removed still opens the older versions in git.

For step 6, take the last commit on `main` of which you know that it is from before the loss.
The list of merged pull requests at GitHub shows it, because GitHub sets those times itself.
Do not go by the dates in the commits, which their author can set as he likes.
In a clone of the repository:

```bash
git fetch origin
git log --oneline <commit>..origin/main
git diff <commit> origin/main
```

`git diff` shows every change that is still there, also one made in a merge.
Look first at the list of keys that may sign commits, if you have one, at `.sops.yaml`, `sops/`, `vars/`, and the login and release keys in `modules/home/users/`.

**If it is the administrator's own computer**, he does the steps on a second computer that has a root key, a release key and his login key.
His commit key is the same on all his computers.
So he replaces it at once, before anything else: until that is merged, whoever has the computer can sign as he does.

Until a server has the release of step 7, it accepts both.
A computer is a member as long as the repository has its machine key, `sops/machines/<hostname>/`.
The other lines that name a Mac go too, as in [Take a Mac out](../set-up/set-up-a-new-mac.md#take-a-mac-out).
The login key is `loginKeys.current` in `modules/home/users/<user>/meta.nix`: put a new one in its place in the same change.
`just host update-ask <hostname>` brings a server the release at once.

For step 8:

- the person's file: new values in it, and [the lost home key removed](../people/secrets-and-keys.md#change-who-can-read-a-file);
- [the token that posts alerts](../people/secrets-and-keys.md#the-alerter-token), if the computer was in the private network;
- [the certificates for telemetry](../people/secrets-and-keys.md#rotating-otel-ca), which have no other way to be withdrawn;
- [the person's token for OmniGraph](../computers/omnigraph.md#access-for-people), if he has one;
- the person's second commit key, which clan made, if it is in use.

**If a security key was lost too**, its PINs still protect it, but replace what it holds.
For the release key that is [Change the release keys](../configuration/release-to-the-servers.md#change-the-release-keys), and for a root key [Changing recipients](../people/secrets-and-keys.md#change-who-can-read-a-file).

## Close a person's accounts for now

For Kanidm, run this on your own computer as [Accounts and sign-in](../people/accounts-and-sign-in.md#prerequisites) describes:

```bash
export KANIDM_URL=https://accounts.scientistexperience.net
nix develop -c kanidm login --name idm_admin
nix develop -c kanidm person validity expire-at <user> now --name idm_admin
```

Nobody can sign in with that account then.
It does not close a site where the person is signed in already, such as Omnigent.

For ironstar and totum, an administrator opens the page "Who may do what" in each, and presses "Take" at the right to use it.
That counts from the next request, and it ends the person's API keys in totum.
The administrator whom the settings name cannot lose this right, so he ends his own keys and sessions.

In Rauthy, end the sessions under Sessions, and look at the account's page under Users for passkeys from the computer.

Once the person has a new passkey and the old ones are deleted, give the rights back.
`expire-at <user> clear` opens the Kanidm account again.
