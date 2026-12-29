# with-sops-identity

Two commands that run one command with one sops identity chosen, so that using the root key or the classical operator key is always a named act, and that refuse to run a deploy while either key is in reach.
The root-key home module (`modules/home/security/root-key.nix`) installs them in the home of every account whose attachment carries `rootKey`, built with that home's `vanixiets.rootKey.identityFile`.

## The commands

`with-root-key [--alone] <command> [args...]` runs the command with `SOPS_AGE_KEY_FILE` set to the root identity file.
That file must hold exactly one `AGE-PLUGIN-YUBIKEY-1` stub; besides it, only comment lines and empty lines are allowed, so a file that also holds a deployer key or any other identity is refused.
sops adds every identity source it finds and replaces none, so without `--alone` the root is added to the caller's own sources: the default key file, `~/.ssh/id_ed25519` and `id_rsa`, and any `SOPS_AGE_*` variable.
With `--alone` the command also gets `HOME` and `XDG_CONFIG_HOME` pointed at a fresh empty temporary directory, and `SOPS_AGE_KEY`, `SOPS_AGE_KEY_CMD`, `SOPS_AGE_SSH_PRIVATE_KEY_FILE`, `SOPS_AGE_SSH_PRIVATE_KEY_CMD` and `GNUPGHOME` unset, so the root is the only identity in reach.
This is the mode that can show that the root key alone decrypts a file.

`with-operator-key <command> [args...]` is always isolated the way `--alone` is.
Its identity is the account's `~/.ssh/id_ed25519` converted by `ssh-to-age -private-key` into a mode-600 file in the temporary directory, beside the empty `HOME`; it is never copied anywhere else and never printed.
sops reads `~/.ssh/id_ed25519` itself only as an ssh identity, which opens stanzas written to the ssh public key and not those written to its `ssh-to-age` image, so this command is the way to decrypt as the operator key.

### The login key's passphrase

When the login key is passphrase-protected, `with-operator-key` asks for the passphrase once, without echo, with a prompt that names the key and says to type it only in your own terminal window, never in an agent's.
It asks only when its standard input and standard error are both terminals, and reads the answer from standard input, never from `/dev/tty`; otherwise it refuses.
That test only keeps the command from hanging on a prompt nobody sees, or from writing one into an agent's pane: an agent can allocate a pseudo-terminal and pass it.
What keeps an agent from using the operator key is the passphrase, which no agent holds.

The passphrase goes to `ssh-to-age -private-key -stdinpass` through a pipe from the shell's builtin `printf`, so it is in no process's arguments or environment; it is never exported, and it is unset as soon as the conversion is done, before the command starts.
`ssh-to-age`'s error output, which on a failure holds the whole key file, never reaches the terminal: a wrong passphrase gives the command's own one-line message.
One attempt only; rerunning the command is the retry.

It is never taken from an argument, a pipe, a file, the environment or the keychain.
A caller with `SSH_TO_AGE_PASSPHRASE` set is refused, because that variable would otherwise sit in the environment of every other program the caller starts.
The keychain is deliberately not used, because the macOS login keychain is unlocked for the whole login session.
Any process of the account, an agent included, could therefore read a stored passphrase without anyone typing it, and the passphrase is there to prevent exactly that.

A login key without a passphrase is still accepted, without a prompt, and the command says on standard error that the operator key derived from it is then protected only by that file's mode.
A login key that is readable or writable by its group or others is refused, as ssh itself refuses it.

Both commands run bash in privileged mode (`bash -p`, from the script's interpreter line, and re-executed that way if started without it).
So where the passphrase or a key is handled, a caller's `BASH_ENV` file is not run and exported shell functions are not imported.
The command they run still receives both from the environment, as before.

### Exit status

The exit status is the command's own, 77 when a deploy is refused, 78 when the identity is missing or malformed, 2 on a usage error, and 130 when the passphrase prompt is interrupted with Ctrl-C.
For `with-operator-key` it is 78, with a one-line message, in these cases:

- `SSH_TO_AGE_PASSPHRASE` is set;
- there is no login key, it is unreadable, it is open to its group or others, or `ssh-keygen` cannot load it;
- the login key is protected and no terminal is attached;
- no passphrase is entered (an empty line or end of input);
- the passphrase does not open the key;
- `ssh-to-age` cannot convert the key.

Both commands also put a directory of guards first on `PATH`, so a deploy started inside the command through `PATH` is refused too.
The temporary directory, with the guards and the converted key, is removed when the command exits, also when it fails or the wrapper receives a hangup, interrupt or terminate signal.
A SIGKILL or a machine crash leaves the directory until the system clears its temporary files.

## Refused forms

Deploys and uploads do not run with a root or operator key in reach.
The exceptions are the three forms in the next section, which decrypt a machine key only the root keys and the recovery key open.
Both commands refuse, on their own command line and inside the command:

- `clan machines update`, `clan machines install` and `clan vars upload`, with their short forms `m`, `u` and `va`, except under `with-root-key` the install and upload forms and under `with-root-key --alone` the update form below;
- `nh os`, `nh darwin` and `nh home` with `switch`, `boot`, `test` or `rollback`;
- `darwin-rebuild` with `switch`, `activate` or `rollback`, `nixos-rebuild` with `switch`, `boot`, `test` or `--rollback`, and `home-manager switch`;
- the programs `vanixiets-activate`, `clan-update-ask`, `fleet-deploy-request` and `home-bootstrap`, and the `darwin-switch`, `nixos-switch` and `home-switch` programs behind the `.#darwin`, `.#os` and `.#home` apps;
- `nix run` or `nix-stock run` of those apps, of `.#default`, of a flake reference with no `#` (the flake's default app, which here is the home switch), and of `clan` or `clan-cli` with the clan arguments above; and the command after `-c` in `nix shell` or `nix develop`;
- any of these behind `sudo`, `doas`, `env`, `nohup`, `nice` or `timeout`.

A command is judged by the name it is given and by the name of the file it resolves to, so a renamed link or a store path of `clan` is judged as `clan`.
Because `just activate` and `just host update-ask` run `nix run` through `PATH`, the `nix` guard refuses them.
A bare flake reference with no `#` is refused even when its default app is harmless; name the app with `#`.

## The install, upload and update `with-root-key` runs

`with-root-key` runs three deploys.
The first is `clan machines install <machine>` followed by nothing but the options the OpenTofu provisioner in `modules/terranix/hetzner.nix` and `gcp.nix` passes, `--update-hardware-config <value>`, `--target-host <value>`, `-i <file>` and `--yes` (the first two also as `--option=value`).
A machine that is switched off and created only when needed (electrum, galena, scheelite) has a machine key that only the root keys and the recovery key open.
So such a machine is installed with a root key: one touch to decrypt its machine key.

The second is `clan vars upload <machine> --directory <dir>` (or `--directory=<dir>`), followed by nothing.
It logs in nowhere: it writes the machine key into `<dir>/key.txt`, from which a person installs it with `sudo install`.
stibnite's machine key is open only to the root keys and the recovery key, and stibnite cannot reach its own mesh address over SSH, so this is how stibnite installs its own key (`packages/docs/src/content/docs/guides/secrets-management.md`, "Installing a darwin host's machine key").

The third, under `with-root-key --alone` only, is `clan machines update <machine> --flake <dir> --target-host <target>`, optionally followed by `--build-host localhost`: the form `clan-update-ask` runs, with nothing else.
`<machine>` is one of the hosts `package.nix` lists in `updateHosts` (cinnabar, magnetite, pyrite, argentum and rosegold), and `<dir>` an existing directory, given as its path or as `path:<path>`.
Only the root keys and the recovery key open those hosts' stored machine keys, which `clan machines update` decrypts to upload, so a person's hand deploy needs a root key; the fleet deployer opens none of them and uploads nothing.
It needs `--alone` so that sops sees the root identity and nothing else: not the account's key file under `~/.config/sops/age`, `~/.ssh/id_ed25519` or a `SOPS_AGE_*` variable.
ssh still works there, because it finds its configuration, keys and known hosts through the account's entry in the password database, not through `HOME`.

Reading clan's source at the locked revision, an update decrypts with the root key once, the machine key at upload, since main has no missing var for clan to generate.
So an update asks for one touch, which the first real deploy confirms.
An update installs the machine key main stores for the host over the key file the host holds.
So do not run an update for a host whose machine key has been replaced on the host while the commit that stores the new key is not on main yet: it would put the earlier key back.

All three forms are allowed on `with-root-key`'s own command line and inside it.
A guard knows it runs under `with-root-key` by the empty file `.with-root-key` in its guard directory, and under `--alone` by the empty file `.alone`.
So the guards of a `with-operator-key` run started inside `with-root-key` refuse the forms, and those of a `with-root-key` run without `--alone` refuse the update.

Every near miss stays refused under both commands:

- another `clan machines` subcommand (`update`, `u`);
- the short forms `m install` and `va upload`;
- an install or upload with no machine;
- an upload without `--directory` (the form that logs in over SSH) or with an empty one;
- any other option (`--flake`, `--phases`, `--debug`) or word;
- a lone `--`;
- a renamed link to `clan`;
- `nix run .#clan-cli -- machines install` or `-- vars upload`;
- either form behind `env`, `sudo` or `nix shell -c`.

For the update the same holds, and also an update under `with-root-key` without `--alone`, a host not in `updateHosts` or starting with `-`, a second machine, `--flake` missing, given as `--flake=<dir>` or naming no directory, no `--target-host`, `--build-host` with anything but `localhost`, and any other option or word.
`with-operator-key` refuses all three forms itself.

`nix run .#terraform`, and `just terraform run`, which runs it, are not refused and never were: `terraform` is not one of the deploy apps.
The app's wrapper puts its own `clan` ahead of `PATH`, so the `clan machines install` its provisioner runs never reaches a guard; `with-root-key nix run .#terraform` runs that install with the root key in reach whatever the guards decide.

## What the guards do not catch

The guards prevent a deploy by accident, not by intent. They do not catch:

- a deploy started by absolute store path from inside a script or program;
- anything that rebuilds `PATH` ahead of the guards, such as entering `nix develop` or a direnv shell and then typing commands, `sudo -s`, or a program whose wrapper puts its own `clan` or `nix` first, as `nix run .#terraform` does;
- running a built `result/activate` or `switch-to-configuration` directly;
- `ssh` to another host and deploying there;
- `nix-shell --run`;
- setting `SOPS_AGE_KEY_FILE` by hand without these commands.

Likewise the passphrase handling stops accidental and unattended reach (an agent, a script, an exported variable or a shell startup file left lying around), not a hostile program running as the same account.
Such a program can wrap or alias `with-operator-key` in a shell startup file, stand in for the terminal, or read keystrokes.

Two decisions depend on another tool's wording.
Whether to prompt depends on `ssh-keygen` saying "incorrect passphrase" for a protected key, and recognising a wrong passphrase depends on `ssh-to-age` saying "decryption password incorrect".
If either tool rewords its message, the command refuses rather than misbehaves: a protected key is refused instead of prompted for, and a wrong passphrase gets the generic conversion refusal.
So read a refusal that first appears after an `openssh` or `ssh-to-age` upgrade with that in mind.

## Tests

`passthru.tests.integration` runs both commands against throwaway software keys, with a test-only stand-in for `age-plugin-yubikey` (`test-plugin.go`) so that a software key behind a stub decrypts.
Each check that could pass without the behaviour it names also runs against a mutant of the script that lacks that behaviour.
The passphrase cases run at a pseudo-terminal from `tty-driver.py` against a login key with a passphrase made inside the test; on Linux they also read every process's `/proc/<pid>/environ` and `cmdline` while `ssh-to-age` and the wrapped command run.
