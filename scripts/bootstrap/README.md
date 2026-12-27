# scripts/bootstrap

The scripts that take a host from no Nix to a working checkout of this repository.
They run before Nix exists and before make may exist, so each is plain bash that runs under the system bash, which is 3.2 on macOS, and each runs alone from any directory as `bash scripts/bootstrap/<name>.sh`.
The Makefile's target of the same name is one line calling the script, and `checks.<system>.bootstrap-scripts` (`modules/checks/bootstrap-scripts.nix`) fails when a target with a script grows any other recipe.

Bash 3.2 rules out associative arrays, `mapfile`, `${var,,}`, `&>>`, negative substring lengths and `wait -n`, and under `set -u` it rejects `"${a[@]}"` for an empty array; `${a[@]+"${a[@]}"}` is the form that works.
shellcheck does not check the bash version; the aarch64-darwin check runs the rows that touch no host path under `/bin/bash`.

## Variables

| Variable | Read by | Default |
|---|---|---|
| `NIX_INSTALLER_VERSION` | `install-nix.sh`, `uninstall-nix.sh` (fallback download) | the contents of `nix-installer-version` |
| `SYSTEMD_RUNTIME_DIR` | `install-nix.sh` | `/run/systemd/system` |
| `CONFIRM` | `uninstall-nix.sh` (`1` skips the uninstaller's prompt) | unset |
| `CI` | `verify.sh` (set: evaluate the devShell rather than enter it) | unset |

make passes a variable given on its command line, or present in its environment, to the script, so `make uninstall-nix CONFIRM=1` and `bash scripts/bootstrap/uninstall-nix.sh` with `CONFIRM=1` in the environment are the same call.

## System-level effects

`install-nix.sh`, `uninstall-nix.sh`, `bootstrap.sh` and `bootstrap-prep-darwin.sh` act beyond the invoking account: they create or remove `/nix`, the build users, the daemon unit and `/etc/nix`, or run `xcode-select --install` and the Homebrew installer.
No check runs them for real: the check runs every script against stubs that record each command.
The real installer runs only when a hosted sandbox's bootstrap, `scripts/sandbox-bootstrap.sh`, installs Nix on Linux by running `bash scripts/bootstrap/install-nix.sh`, and when a person bootstraps a Mac.
`verify.sh`, `check-secrets.sh` and `install-direnv.sh` only read or install into the invoking user's Nix profile.

Before the next real Mac bootstrap after a change to these scripts, run the Mac path once in a throwaway clone of a macOS image without Nix, preferably also without the Command Line Tools:

```bash
bash scripts/bootstrap/bootstrap-prep-darwin.sh
bash scripts/bootstrap/bootstrap.sh
make uninstall-nix CONFIRM=1 && make bootstrap && make verify
```

The first runs with no make present, the second installs Nix and direnv, and the third, in a new shell, shows uninstall and install compose to the identity.

Both installer scripts download the nix-installer release into a fresh directory from `mktemp -d` under `$TMPDIR` (or `/tmp`), which only the invoking user can write, and remove it on exit, including after a failure or an interrupt.
The installer re-executes itself under sudo from that directory, so it stays until the installer exits, and no script runs a file from a path another user could have written; `uninstall-nix.sh` stops with a non-zero status when its fallback download fails.

## Bumping the nix-installer pin

`nix-installer-version` holds the [NixOS/nix-installer release](https://github.com/NixOS/nix-installer/releases) both installer scripts use.
The release tag tracks the Nix it embeds (`flake.nix`: `nix.url = github:NixOS/nix/<tag>`), so the pin is also the Nix that bootstrap lands; the 2.x line is current, because nix-installer removed its 3.x tags.
Verify a bump on a real host, or the throwaway clone above, with the composition the uninstaller exists for:

```bash
make uninstall-nix CONFIRM=1 && make bootstrap && make verify
```

The uninstaller must be the copy the install left at `/nix/nix-installer`, because the receipt is version-checked and a binary older than the recorded plan refuses it.
So the pinned release is only `uninstall-nix.sh`'s fallback for a host whose copy is gone, and it works there only when the receipt is not newer than the pin.

## Upstream behaviour the scripts rely on

These references were recorded against nix-installer 2.35.4; the line ranges are as recorded then and drift with upstream, so search for the named symbol.

- `setup_standard_config` in `src/action/common/place_nix_configuration.rs` (98-154) writes `/etc/nix/nix.conf` with `extra-experimental-features = nix-command`, `auto-optimise-store = true` (Linux only), `always-allow-substitutes = true`, `max-jobs = auto` and `bash-prompt-prefix`.
  It appends flakes (105-112) and `extra-nix-path` (126-131) only when `--enable-flakes` is passed, an option of `src/settings.rs` (193-204) present since tag 2.34.4; releases through 2.33.0 wrote `nix-command flakes` unconditionally.
- The only other route to flakes is an interactive prompt in `src/cli/subcommand/install/mod.rs` (119-137), which `--no-confirm` suppresses, so `install-nix.sh` passes `--enable-flakes`.
- `check_systemd_active` in `src/planner/linux.rs` (244-254) makes the same single test as `install-nix.sh`, that `/run/systemd/system` exists (sd_booted(3)), and names `--init none` in its failure text.
  When the test fails, `install-nix.sh` passes `linux --init none` as root and stops as non-root, because without root nix-installer would re-execute itself under sudo and leave a Nix the invoking user cannot use.
- `src/cli/subcommand/uninstall.rs` reverses exactly the plan recorded in `/nix/receipt.json`, and refuses a receipt newer than itself while naming `/nix/nix-installer` as the fix (110-149); removing `/nix` by hand leaves the build users, the daemon unit and the shell profile snippets behind.
- `ensure_root` in `src/cli/mod.rs` (133-141) re-executes the installer under `sudo --set-home`, so neither script calls sudo.

The fleet side of the same settings:

- Every host declares `nix-command` and `flakes`: `modules/system/nix-settings.nix` for NixOS and `modules/darwin/base-essentials.nix` for darwin.
- `auto-allocate-uids`, which `modules/darwin/nix-settings.nix` adds on darwin, is left out of bootstrap: the experimental feature only lets Nix accept the setting of that name, which is true only on magnetite and pyrite (`modules/machines/nixos/{magnetite,pyrite}/default.nix`), paired with `extra-system-features = uid-range` for systemd-nspawn tests, and Nix's `getDefaultSystemFeatures` (`src/libstore/globals.cc`) already adds `uid-range` on Linux.
  Bootstrap's `nix.conf` is replaced at the first `just activate` from the host's own modules.
