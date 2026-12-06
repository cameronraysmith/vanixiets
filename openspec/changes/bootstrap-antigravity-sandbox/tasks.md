## 1. Setup app

- [x] 1.1 Parameterise the setup sidecar by `A`, `L`, `U` and `H` and move it to `modules/apps/sandbox-setup.{nix,sh}`, building `claude-sandbox-setup` and `sandbox-setup` — verify: `nix eval` of both packages' drvPaths; the evaluated `claude-sandbox-setup` text differs from the previous one only by the four assignments, the sidecar's header and the `$H`/`$U` substitutions; both build (shellcheck) on aarch64-darwin
- [x] 1.2 Declare `flake.lib.sandboxSetupProfiles` for claude-sandbox and antigravity — verify: the `claude-sandbox-setup-script` check builds, and fails evaluation when an entry's directory differs from its home configuration

## 2. Profile

- [x] 2.1 Add `flake.users.antigravity` under `modules/home/users/antigravity/` — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".activationPackage.drvPath`
- [x] 2.2 Keep claude-sandbox's activation package unchanged — verify: its drvPath, evaluated before and after, is identical
- [x] 2.3 Add `home-manager-antigravity` and `package-sandbox-setup` size classes and the home configuration name — verify: build `checks.{x86_64-linux,aarch64-darwin}.test-size-classes` and `checks.x86_64-linux.structure-home-configurations`

## 3. Install step

- [x] 3.1 Add `scripts/sandbox-bootstrap.sh`, the Makefile's `sandbox-bootstrap` wrapper and `.agents/environment.json` (`bash scripts/sandbox-bootstrap.sh || true`) — verify: `bash -n` and `shellcheck` on the script; `make -n sandbox-bootstrap` shows only the script call; stub runs stream installer and `nix` lines to the terminal and `install.log`, an installer exit 7 gives 7 without running `nix`, a `nix` exit 3 gives 3, and `bash -e -c 'bash scripts/sandbox-bootstrap.sh || true'` exits 0; `jq -e 'keys == ["install"]'`; the check holds the script's `nix run` command to `lib/caches.nix`, its `/etc/environment` step, the install command and the wrapper
- [x] 3.2 Track only `.agents/environment.json` — verify: `git check-ignore -v` still ignores `.agents/.context-inputs-sha256`, `.agents/.context-compile-key` and `.agents/skills/`, and not `.agents/environment.json`
- [x] 3.3 Put `/nix/var/nix/profiles/default/bin` on an Antigravity `PATH=` line, bare or quoted, in the script before `sandbox-setup` runs, through `sudo -n` and following a symlinked file — verify: the script against temp copies changes the measured line, leaves an updated line and a double-quoted Ubuntu line alone, and a second run changes nothing; without passwordless sudo it prints `cannot write <path> without sudo` and leaves the file; `sandbox-setup`'s rewrite of each result gives its own order and is then a no-op

## 4. Profile selection and the platform's gh

- [x] 4.1 Select the profile by `SANDBOX_PROFILE`, else `antigravity` where `/opt/antigravity/bin` exists, falling back to the invoking user's name, with no `root` mapping — verify: `sandbox-setup` run with `SANDBOX_PROFILE=nonesuch` and with none as a user with no profile prints the known-profiles line, exits 0 and creates no file; the generated `claude-sandbox-setup` script is byte-identical to the previous one
- [x] 4.2 Keep `/opt/antigravity/bin` first in the last `PATH=` line from `sandbox-setup`, for profiles whose `etcEnvironmentPath` is true, accepting bare, double- and single-quoted values and moving the Nix directories an earlier install step put first — verify: `update_etc_environment` over each form, rerun on its own output, changes nothing the second time; on a file neither writable nor writable through `sudo`, it prints one line, leaves the file unchanged and returns 0
- [x] 4.3 Disable the profile's gh git credential helper, and keep a writable `~/.gitconfig` holding the profile's git author for the platform's launcher — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".config.programs.gh.gitCredentialHelper.enable` is `false`; the activation step against a temp `HOME` seeds an absent file, changes only `user.name` and `user.email` in a file with the launcher's noreply `[user]` block and credential section, leaves a symlink and an already-correct file alone, and `git config --global --get user.email` then prints the profile's address
- [x] 4.4 Hold the install command, the wrapper and the script's `nix run` command and `/etc/environment` step in the `claude-sandbox-setup-script` check, which shellchecks the script, fails when it mentions `make` or `scripts/bootstrap/install-nix.sh` is missing, and runs it unmodified from a fixture tree against stubs and fixtures (nix exiting 3 and 0, a stub installer exiting 7 and one succeeding, bare, double- and single-quoted PATH lines run twice, a symlinked file, and no passwordless sudo) — verify: the check builds on x86_64-linux, and fails when a row's expected status is changed

## 5. Integration Verification

- [ ] 5.1 After the change lands and nixbot publishes `home-manager-antigravity`, start an Antigravity conversation on the repository — verify: `~/.local/state/sandbox-bootstrap/install.log` shows `sandbox-setup: setting up profile antigravity as antigravity` and the `/etc/environment` line, `setup.log` has a `mode=tracked` marker with `activate=0`, `report.json` lists the profile's files, `command -v gh` in an agent command prints `/opt/antigravity/bin/gh`, and `gh auth status` prints no `could not lock config file` error and leaves `credential.helper` in `~/.gitconfig`
- [ ] 5.2 Record whether the agent sees `~/.gemini/GEMINI.md` and the skills manifest (A619), and whether the install reran in a second conversation (A616)
