# reader-reencryption

Five programs that replace the readers of the repository's sops files with a renewed data key.
They are on `PATH` in the dev shell.
Each program's header says what it refuses.

| program | what it does | key it needs |
|---|---|---|
| `replace-keys-and-reencrypt --expect COMMIT [DIR]` | makes the new keys the repository stores, then runs the three programs below in order and checks the result | one that opens every file as it stands, and the recovery key at the end |
| `apply-public-halves [PUB_DIR]` | writes new public halves into `.sops.yaml`, the `key.json` files and the registry, and plans every file's readers in `PUB_DIR/table.tsv` | none |
| `reencrypt-all <table.tsv>` | one `sops rotate` per file of the table | one that opens every file it rotates |
| `compare-reencrypted <table.tsv>` | opens every file with a reader that stays and compares each rotated file with its version at the parent commit | the recovery key in `REENCRYPTION_RECOVERY_KEY`, and one that opens the parent versions |
| `unset-leaf <leaf> <file>...` | removes one top-level leaf from each file | one that opens every file |

The last four stand alone.
The first is the one a person runs for a whole re-encryption; the plan it follows is `plan.json`.

## One re-encryption with `replace-keys-and-reencrypt`

It is run by a person, in a terminal, in a workspace made at the prepared change:

```sh
with-operator-key replace-keys-and-reencrypt --expect <commit of the prepared change>
```

`with-operator-key` asks for the login key's passphrase once, for the whole run.
Nothing else is asked until the comparison, which asks for the recovery key.

`--expect` names the commit the workspace was made at, or at least its first 12 characters.
The command refuses to start unless the commit under the working copy is that one, which in a jj workspace is the parent of the working-copy commit (`jj log -r @-`), and unless that commit has the content of the prepared change.

### Its directory

The command keeps what it needs between runs in one directory, `~/.local/state/vanixiets-reencryption` unless another is named after `--expect COMMIT`:

| directory | what it holds |
|---|---|
| `public` | one file per key, named after the key and holding its public half, and the two tables |
| `private` | the private halves of the two keys kept outside the repository, mode 600 in a directory of mode 700 |

It is in the account's home as the password database names it, because `with-operator-key` points `HOME` elsewhere, and a restart of the machine does not empty it.
It is made by the command itself, with no key in reach and by the person or an agent session of the same account:

```sh
replace-keys-and-reencrypt --make-directory
```

That makes the directory, `public` and `private`, each for this account alone, and touches nothing already in them.
On a Mac it also marks the directory as left out of Time Machine (`tmutil addexclusion`), which otherwise copies the home, and the two private halves in it, into a backup every hour.
On Linux there is nothing to mark, and it says so.
The re-encryption refuses to start, naming that command, when the directory is missing, when it or `public` belongs to another account or can be written by one, and on a Mac when Time Machine does not leave it out (`tmutil isexcluded`).

### Before it

`public` holds one file per key that is made where it is used: the six home keys made in their accounts on the Macs.
The command refuses to start without them.
It makes every other key of the plan itself.

### Its steps

Each step is named before it runs and followed by `ok <step>` and what it did.

| step | what it does | what it writes |
|---|---|---|
| 1 start checks | refuses unless the run can be completed and resumed. Among the checks are that the identity in reach opens every stored key file that is read, and that sops encrypts a trial value, which is thrown away, to the readers every stored key gets. So a reader sops cannot encrypt to is found before any key is made | nothing |
| 2 new keys stored alone | a new identity for each machine that is switched off | `sops/secrets/<machine>-age.key/secret`, `public/<machine>` |
| 3 new keys stored ahead of the earlier key | for each machine that is running, a file with the new identity first and the earlier one after it, so a rollback still decrypts | the same |
| 4 new keys stored for other new keys to read | the home key the NixOS machines hold, readable by their new keys | `secrets/bridge/crs58-age-key.enc`, `public/crs58-home-nixos` |
| 5 new keys kept outside the repository | the local k3d cluster's key and the cloud environment's key | `private/<name>` and `public/<name>` |
| 6 public halves | `apply-public-halves` | `.sops.yaml`, the `key.json` files, the registry, the two tables |
| 7 re-encryption | `reencrypt-all` | every other encrypted file |
| 8 leftover files | finds no scratch file in the tree or in `private` | nothing |
| 9 comparison | `compare-reencrypted`, and for each stored key file the public half of the identity it holds first | nothing |

A new identity is held in memory until it is stored.
Its public half is in `public` as `<name>.new` before the private half is stored and as `<name>` after, so a public half under its final name always has a stored private half.

Step 1 also names two things it leaves alone: the private files still in `private`, and a directory `with-sops-identity.*` in the temporary directory, which a killed `with-operator-key` or `with-root-key` leaves with the identity it derived, together with the `rm -rf` that removes it.

### The recovery key

Step 9 prints that the comparison has been reached and asks for the recovery key.
It is pasted at the terminal, which does not show it, and the clipboard is cleared straight after it is read, also when the prompt is interrupted.
Either the identity line or the whole key file, comment lines included, may be pasted; the command reads on until an identity line is complete.
The key goes to `age-keygen -y` on standard input and, as `SOPS_AGE_KEY`, to each sops process that opens a current file.
It is never in the command's own environment or in a file.
While those processes run, root and every process of the same account can read it there, which is what holds for the operator key under `with-operator-key` for the whole run.

### After it

The command exits 0 only when the comparison has passed, and ends with a summary: what it made, what it rotated, the comparison's result and what follows.
Nothing outside the machine has been changed by then.
The summary lists what the person does with the two files in `private`: the password-manager items, the GitHub Actions secret and the cloud environment's setting.
Those two files are the only copies until then.
They stay in `private`, and every later run says that they are still there, until the person removes the directory with the `rm -rf` the summary prints.
The summary says to do those acts and the `rm -rf` straight away, before any copy of the home made by hand: Time Machine leaves the directory out, and a copy to an external disk does not.
The command commits nothing and runs no jj command; the keyless checks, the squash and the publication follow it.

### Stopping and resuming

The same command resumes after any stop.
What is done is read from the tree and the directory, never from a record of an earlier run:

| what the run finds | what it does |
|---|---|
| `public/<name>` | the key is done |
| a stored file with exactly its planned readers, and `public/<name>.new` | the private half is stored: the public half takes its final name |
| `public/<name>.new`, and a stored file with its earlier readers | the key was never stored: the file is removed and the key made again |
| `private/<name>` without `public/<name>` | the public half is read from the private file; the key is not made again |
| `public/<name>` of a key kept outside the repository without `private/<name>` | it stops before anything is made: it cannot tell a key the person stored and removed from one that was lost |
| every place holding its new public half, and both tables | the public halves are done |
| a file whose readers are the table's | it is not rotated again |

The comparison runs on every run.
A second run on a finished tree changes nothing, asks for the recovery key and compares again, for as long as `private` still holds its files.

A stop prints the step, what failed with sops' own message where sops failed, and the command that resumes, with the path the command was called by.
A kill or a power loss can leave a scratch copy beside a file (`.<name>.storing` in the tree or in `private`, `.<name>.applying`, `.<stem>.reencrypting<suffix>`); the next run names it and the `rm` that removes it, and changes nothing until it is gone.

### Starting over

Before anything is committed, the tree goes back to the prepared change with `jj restore --from @-` in that workspace.
The public halves of the keys this command made are then removed from `public` with the `rm` the command prints when it cannot go on.
The keys in `private` are kept and used again.

## Replacing one running machine's key

`--machine-key NAME` replaces the key of one running machine of the plan, decrypting with that machine's own current key, which reads exactly the files to rotate and is the key being retired.
It is run by a person on that machine, in a terminal, in the repository's working copy, whose parent may join the prepared change with other changes:

```sh
sudo cat /var/lib/sops-nix/key.txt | replace-keys-and-reencrypt --machine-key NAME --expect <commit of the prepared change> DIR
```

The command reads the installed key file from standard input before it prints anything, so sudo's password prompt stands alone at the terminal.
It holds the key in memory and gives it, as `SOPS_AGE_KEY`, only to the sops processes that open a file it rotates or a version at COMMIT, in an environment with no other identity source and an empty `HOME`.
`DIR` is made beforehand with `--make-directory DIR` and holds only this run's public half and tables.

`--expect` names the prepared change's commit, which must be the commit under the working copy or one of its ancestors.
Every file the run writes must be the same at that commit as under the working copy, so the change that receives the result holds what the run started from.
The current key is the one `sops/machines/NAME/key.json` names at that commit, the piped file must hold its identity, and the stored file there must not already have the readers a new key gets.

| step | what it does |
|---|---|
| 1 start checks | the checks above, the directory and scratch-file checks of the whole run, and a trial encryption to the planned readers |
| 2 new key stored ahead of the earlier key | a new identity, then the current one and no other, encrypted to the plan's readers |
| 3 public halves | `apply-public-halves` for that key alone |
| 4 re-encryption | `reencrypt-all`, with the current key's identity as the only one in reach |
| 5 leftover files | as in the whole run |
| 6 comparison | each rotated file opened with the new identity alone and compared with its version at COMMIT opened with the current key; the stored file's identities checked against the new public half and the current key |
| 7 installed key | `/var/lib/sops-nix/key.txt` (`--installed` names another file) read through `sudo`, and the step refuses, writing nothing, unless it holds the current key; then the stored file's contents written there with mode 400, as clan's upload writes it, and its public halves read back |

The new identity is in memory from step 2 to the end of the run.
A run that finds the key stored by an earlier run cannot open the stored file with the machine's key, so it opens it with the caller's own identity.
When that identity does not open it either, the run stops and says to run the same command under `with-root-key`, one touch.
A run that finds the key stored never makes it again.
The command writes nothing outside the repository, `DIR` and the installed key file, runs no jj command and commits nothing.

### On another machine, over ssh

`--install-over-ssh LOGIN@HOST` installs the key on HOST instead of here, so the command runs at a workstation for a machine it reaches over ssh.
The installed key file is then piped in over ssh too, and the command reads and writes it through `ssh LOGIN@HOST`: directly when LOGIN is root, through `sudo -n` otherwise, so a login whose sudo asks for a password is refused rather than prompted.

```sh
ssh root@cinnabar.vanixiets.internal cat /var/lib/sops-nix/key.txt \
  | replace-keys-and-reencrypt --machine-key cinnabar --expect <commit> DIR --install-over-ssh root@cinnabar.vanixiets.internal
ssh cameron@argentum.vanixiets.internal sudo -n cat /var/lib/sops-nix/key.txt \
  | replace-keys-and-reencrypt --machine-key argentum --expect <commit> DIR --install-over-ssh cameron@argentum.vanixiets.internal
```

Each machine's run takes its own `DIR`, since the directory's tables belong to one run.
Runs for several machines follow one another on the same working copy with the same `--expect`.
A file that two of the machines read is rotated by each of those two machines' runs in turn, and each run's comparison opens the version at COMMIT with that run's own current key.
A squash into the prepared change between two runs rewrites its commit, so the next run names the new one.

## Removing a leaf from several files

```sh
with-operator-key unset-leaf ssh-signing-key secrets/home-manager/users/{crs58,raquel,janettesmith,christophersmith,runner}/secrets.yaml
```

One passphrase for the five files.
A file that does not have the leaf is left as it is, so the same command resumes after a stop; the last five lines read `<file>: false`.

## Tests

`checks.<system>.package-reader-reencryption-test-<program>` runs each program's tests on throwaway keys made in the test, and then each mutant of the program, a copy with one rule removed, against the test that must fail on it.
The tests of `replace-keys-and-reencrypt` run it at a pseudo-terminal and end a run, as a kill ends it, between every two steps and inside a step.
One of its mutants, which leaves the terminal's line editing on while the recovery key is read, is run on aarch64-darwin only: macOS cuts a pasted line longer than its terminal line, and Linux does not.
