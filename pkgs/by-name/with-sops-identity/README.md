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
A login key that is absent, passphrase-protected or readable by others is refused rather than prompted for.
sops reads `~/.ssh/id_ed25519` itself only as an ssh identity, which opens stanzas written to the ssh public key and not those written to its `ssh-to-age` image, so this command is the way to decrypt as the operator key.

Both commands also put a directory of guards first on `PATH`, so a deploy started inside the command through `PATH` is refused too.
The temporary directory, with the guards and the converted key, is removed when the command exits, also when it fails or the wrapper receives a hangup, interrupt or terminate signal; a SIGKILL or a machine crash leaves it until the system clears its temporary files.

The exit status is the command's own, 77 when a deploy is refused, 78 when the identity is missing or malformed, and 2 on a usage error.

## Refused forms

Deploys and uploads run only from a deployer's key file that holds no root stub, so both commands refuse, on their own command line and inside the command:

- `clan machines update`, `clan machines install` and `clan vars upload`, with their short forms `m`, `u` and `va`;
- `nh os`, `nh darwin` and `nh home` with `switch`, `boot`, `test` or `rollback`;
- `darwin-rebuild` with `switch`, `activate` or `rollback`, `nixos-rebuild` with `switch`, `boot`, `test` or `--rollback`, and `home-manager switch`;
- the programs `vanixiets-activate`, `clan-update-ask`, `fleet-deploy-request` and `home-bootstrap`, and the `darwin-switch`, `nixos-switch` and `home-switch` programs behind the `.#darwin`, `.#os` and `.#home` apps;
- `nix run` or `nix-stock run` of those apps, of `.#default`, of a flake reference with no `#` (the flake's default app, which here is the home switch), and of `clan` or `clan-cli` with the clan arguments above; and the command after `-c` in `nix shell` or `nix develop`;
- any of these behind `sudo`, `doas`, `env`, `nohup`, `nice` or `timeout`.

A command is judged by the name it is given and by the name of the file it resolves to, so a renamed link or a store path of `clan` is judged as `clan`.
Because `just activate` and `just host update-ask` run `nix run` through `PATH`, the `nix` guard refuses them.
A bare flake reference with no `#` is refused even when its default app is harmless; name the app with `#`.

## What the guards do not catch

The guards prevent a deploy by accident, not by intent. They do not catch:

- a deploy started by absolute store path from inside a script or program;
- anything that rebuilds `PATH` ahead of the guards, such as entering `nix develop` or a direnv shell and then typing commands, or `sudo -s`;
- running a built `result/activate` or `switch-to-configuration` directly;
- `ssh` to another host and deploying there;
- `nix-shell --run`;
- setting `SOPS_AGE_KEY_FILE` by hand without these commands.

## Tests

`passthru.tests.integration` runs both commands against throwaway software keys, with a test-only stand-in for `age-plugin-yubikey` (`test-plugin.go`) so that a software key behind a stub decrypts; each check that could pass without the behaviour it names also runs against a mutant of the script that lacks it.
