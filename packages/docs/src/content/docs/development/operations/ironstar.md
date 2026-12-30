---
title: ironstar
description: "How the first administrator of an ironstar server gets in, where a host's copies of its database and tables are, how to restore one, what remains to be done afterwards, and how to go back."
---

This runbook covers an ironstar server that a host runs through `flake.modules.nixos.ironstar` (openspec change `add-ironstar-service`).
`<name>` is the instance's name in `vanixiets.ironstar`.
magnetite runs `main`, the real one, at `ironstar.scientistexperience.net`, and `stage`, which follows a link and has made-up data, at `ironstar.sciexp.internal`.
Both answer the members of the mesh only.

## The first administrator

A new server knows nobody, and nobody can give a right until the settings name one account.

1. Deploy with `signIn.admin` unset.
2. Make an account with a passkey at the sign-in server, or use the one you have there.
3. Open ironstar's address and sign in.
   The page "You are signed in" shows two values: your number at ironstar, and your account at the sign-in server.
4. Set `vanixiets.ironstar.<name>.signIn.admin` to the second one, the account, and deploy again.
5. Load the page again: it is ironstar's first page now, and `/people` lets you give others the right to use it.
   Each change there asks for your passkey anew.

Everybody else signs in once and sends you the number, because `/people` lists numbers and no names.

## The state

`/var/lib/ironstar-<name>` holds the database `ironstar.db` and the folder `tables`.
The database is open in the server, and no other program may open it while the server runs, `sqlite3` included: both would write as if they were alone.
To look into it, make a copy and open that.
Nothing in `tables` may be deleted or changed by hand, because the table `__manifest` there lists the others and the database names them.

## The copies

Each night at 02:00 UTC `ironstar-<name>-copy.service` fills `/var/lib/ironstar-<name>/backups`:

- `ironstar_<unix time>.db`, a copy of the database for each of the last three days;
- `tables`, the tables for all of these copies.

They are lost with the host unless its own backup takes the whole directory elsewhere.
They hold everything people wrote, unencrypted.
While the server is down the unit fails and makes no copy.

To make one now, as root:

```bash
systemctl start ironstar-<name>-copy
```

## Restore a copy

As root on the host:

```bash
ironstar-<name> restore /var/lib/ironstar-<name>/backups/ironstar_<unix time>.db
```

For a copy from the host's backup, put the database and its folder `tables` side by side in any directory, and give the path of the database.

The command reads the copy through while the server still runs, and changes nothing if the file is damaged or something else.
It refuses the database itself.
Then it stops the server, puts the copy and the tables beside it in place, ends every session, starts the server and waits until it answers.
ironstar cannot be reached meanwhile.
Without a folder `tables` beside the file it restores the database alone, and leaves the tables as they are.

If ironstar does not run with the copy, the command puts everything back, starts the server on it, and says so.
The file you gave stays where it was.
The reason is in what the command printed or in `journalctl -u ironstar-<name>`.
A copy made by a newer version of ironstar is one: deploy that version first.

If it says that the folder `before-restore` is there, an earlier restore was cut off, by a reboot for instance.
That folder holds the database, and the tables if they were to be replaced, from before.
Move it to another directory, then restore its `ironstar.db`, or the copy, with the same command.

## What remains to be done

Everything is as it was when the copy was made, except that nobody is signed in: the command ends all sessions, because whoever signed out since then would otherwise be signed in again.

1. Rights that were taken away since then are back.
   Look through `/people` and take them away again.
2. What was there before is in `/var/lib/ironstar-<name>/replaced`.
   Delete the folder once the restored state is right.
   The next restore that succeeds replaces it.

## Go back

```bash
ironstar-<name> restore /var/lib/ironstar-<name>/replaced/ironstar.db
```

## A release with a new version

Before a new version gets the data, the service copies them to `/var/lib/ironstar-<name>/versions/kept/<form>` and tries the version on a second copy.
The form is a number in the database, which rises when an older version could not work with the data any more.
If the new version raises it, ironstar cannot be reached until the host has accepted the release and starts from it, usually for a minute or two.
`systemctl status ironstar-<name>` says "active" meanwhile, and the journal says what the service waits for.
If it stays that way, look at `/run/start-up-system/path`: it names the system that a restart of the host brings.

An instance with `announceTo` posts one quiet notice, its `announcement`, to that ntfy topic once the new version has the data and answers.
Its host has to name `ironstar-<name>-announce` in `notifiedUnits` of `modules/lib/observability-hosts.nix`.
The alert `FAILED ironstar-<name>-announce.service` means that a version has the data and did not answer within five minutes: read `journalctl -u ironstar-<name>`, and go back by a release.

After a release that goes back to the version before, one of two things happens:

- The form is the same: ironstar runs on with everything.
- The form had risen: the service serves nothing, and `journalctl -u ironstar-<name>` names the command that puts the kept copy back.
  What was entered since the new version took over is lost with that.
  To keep it, release the newer version again instead.

## A trial copy that follows a link

An instance with `followsLink` runs the build that a link leads to, and has neither copies nor the command `ironstar-<name>`.
`ironstar-<name>-follow.timer` starts the server three minutes after the timer itself was started, and looks for a new build every five minutes.
After a switch of the system it is therefore normal that the server does not run yet, or still runs with its former settings.
To look at once, as root:

```bash
systemctl start ironstar-<name>-follow
```

A new secret or a changed setting counts from the next start: `systemctl restart ironstar-<name>`.
To stop such a server for longer, stop the timer too:

```bash
systemctl stop ironstar-<name>-follow.timer ironstar-<name>
```

If a new version does not start on the data of an older one, throw the made-up data away: stop both as above, delete `/var/lib/ironstar-<name>`, run `systemd-tmpfiles --create`, and start the timer again.
