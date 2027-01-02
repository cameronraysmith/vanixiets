# Accounts and sign-in

Two servers on magnetite know the people, and each serves other sites.
Nobody has a password there: people sign in with a passkey, which lies in their phone, their computer or a security key.

| You want to use | Account at | Who lets you in |
|---|---|---|
| Matrix, Omnigent, the dashboards | Kanidm, `https://accounts.scientistexperience.net` | membership of a [group](#who-may-use-which-site) |
| Gitea | Kanidm too, [linked to your account](#gitea) in Gitea | the same, and Gitea's administrator |
| ironstar, totum | Rauthy, `https://auth.scientistexperience.net` | a right in the app itself |
| `matrix.sciexp.internal` | that server itself, with a name and password | its administrator |

ironstar, totum, Rauthy and `matrix.sciexp.internal` open only in [the private network or the tailnet](../set-up/private-network-and-tailnet.md).

**If you have lost your passkey**, call an administrator, and see [Lost passkey or credential recovery](#lost-passkey-or-credential-recovery).

## Prerequisites

This is for administrators.
Run every `kanidm` command on your own computer, in the folder of a clone that has `flake.nix`: the development shell brings the program.

The administrator of people and groups is `idm_admin`.
Its password is in the repository, and a root key opens it.
**First keep the clipboard on this Mac:** turn Handoff off in System Settings, under General, AirDrop & Handoff, and end every program that records the clipboard.
Then, in [a fresh clone](secrets-and-keys.md#in-a-fresh-clone), in a terminal of your own, this puts the password there:

```bash
with-root-key --alone clan vars get --flake "path:$PWD" magnetite kanidm-idm-admin-password/password | pbcopy
```

Log in, and paste it at the prompt:

```bash
export KANIDM_URL=https://accounts.scientistexperience.net
nix develop -c kanidm login --name idm_admin
```

Empty the clipboard with `pbcopy < /dev/null`, and only then turn Handoff on again.
Do not use `cb` for a password: `cb clear` leaves it readable in the history that it keeps.

A few steps need the administrator of the system instead, `admin`, whose password is `kanidm-admin-password/password`.

## Add an account at Kanidm

```bash
nix develop -c kanidm person create <user> "<Display Name>" --name idm_admin
nix develop -c kanidm person update <user> --mail <email> --name idm_admin
nix develop -c kanidm group add-members matrix_users <user> --name idm_admin
nix develop -c kanidm person credential create-reset-token <user> --name idm_admin
```

The last command prints a link and a picture of it.
**Before you send the link, call the person on a number that you already have:** whoever opens it gets the account.

- Send it through Signal or iMessage, or let the person scan the picture beside you. Never use a text message, plain mail or a channel that keeps a log.
- It holds for an hour. `--ttl 86400` at the end of the command makes that a day, which is the most.
- The person opens it and registers a passkey.

The mail address is what Matrix and Omnigent know the person by, so set it before the first sign-in.

## Add an account at Rauthy

An administrator makes the account on `https://auth.scientistexperience.net`, under Users.
No mail is sent, so fetch the link with which the person registers a passkey yourself: on magnetite, as root, in a terminal of your own, with the address of the account at its prompt:

```bash
rauthy-main link
```

Call the person before you send it, as above.

Then the person signs in to ironstar or totum once.
ironstar shows them a number, which they send to its administrator, because the list of people there has numbers and no names.
He gives the right to use it on the page "Who may do what".

## Who may use which site

| Group in Kanidm | Opens |
|---|---|
| `matrix_users` | Matrix, with a client such as `https://app.cinny.in/login/matrix.scientistexperience.net` |
| `omnigent_users` | Omnigent, `https://omni.scientistexperience.net` |
| `perses_users` | the dashboards, `https://obs.scientistexperience.net`, and the sign-in to Gitea |

```bash
nix develop -c kanidm group list-members perses_users --name idm_admin
nix develop -c kanidm group add-members perses_users <user> --name idm_admin
nix develop -c kanidm group remove-members perses_users <user> --name idm_admin
```

The person needs no new passkey.
A new group counts from the next sign-in, and the site then has a card on the person's page at `https://accounts.scientistexperience.net/ui/apps`.

A removed member cannot sign in again.
A sign-in that is already open lasts longer: at the dashboards up to 8 hours, and at Omnigent and Matrix until it ends there.

Members stand only in Kanidm, and not in the repository, where `modules/nixos/kanidm.nix` declares the groups without members. A release leaves the members as they are.

### Gitea

Gitea does not make accounts from Kanidm.

1. Gitea's administrator creates the account, and an administrator of Kanidm adds the person to `perses_users`.
2. The person signs in to `https://git.scientistexperience.net` with the password from Gitea.
3. Under Settings, Security, Link Account, they choose `kanidm`.

From then on the card "Gitea" signs them in.
Their tokens and SSH keys there do not depend on this.

## Lost passkey or credential recovery

**Call the person first, on a number that you already have.**
Whoever writes that a passkey is lost may be somebody else, and the link gives them the account.

**At Kanidm**, make a new link, and send it as above:

```bash
nix develop -c kanidm person credential create-reset-token <user> --name idm_admin
```

The groups and everything in the sites stay.
Once the person has the new passkey, they delete the lost one on their own page.

**At Rauthy**, somebody first asks for a new link on the sign-in page, with the address of the account. Then run `rauthy-main link` on magnetite, as root, and give that address at the prompt.

**If nobody can log in as `idm_admin` any more**, magnetite can give any account a new password:

```bash
ssh magnetite.sciexp.internal
sudo "$(systemctl cat kanidm | sed -n 's|^ExecStart=\(/[^ ]*/kanidmd\) .*|\1|p')" recover-account -c /etc/kanidm/server.toml <user>
```

It prints the password, so do this in a terminal of your own and not in the window of an agent.

## Close an account

[Close a person's accounts for now](../when-something-is-down/a-computer-is-lost-or-stolen.md#close-a-persons-accounts-for-now) has the steps, and [When somebody leaves](add-or-remove-a-person.md#when-somebody-leaves) what else belongs to it.

## When a sign-in fails

| What the person sees | Cause |
|---|---|
| "Access Denied" with a number | They are not in the group of that site. |
| no card for the site on their page | The same. |
| a page "Link Account" in Gitea | Their account there is not linked yet; signing in with Gitea's password links it. |
| Omnigent refuses them | Their mail address in Kanidm is missing or another one. |
| ironstar shows "You are signed in" and nothing else | Nobody has given them the right to use it yet. |
| nobody can sign in | [Nobody can sign in](../when-something-is-down/first-steps.md#nobody-can-sign-in) |

Accounts are copied every night: see [Restoring Kanidm](../when-something-is-down/backups-and-restoring.md#restoring-kanidm) and [Restoring Rauthy](../when-something-is-down/backups-and-restoring.md#restoring-rauthy).
