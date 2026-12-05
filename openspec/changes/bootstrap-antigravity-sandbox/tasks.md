## 1. Setup app

- [x] 1.1 Parameterise the setup sidecar by `A`, `L`, `U` and `H` and move it to `modules/apps/sandbox-setup.{nix,sh}`, building `claude-sandbox-setup` and `sandbox-setup` — verify: `nix eval` of both packages' drvPaths; the evaluated `claude-sandbox-setup` text differs from the previous one only by the four assignments, the sidecar's header and the `$H`/`$U` substitutions; both build (shellcheck) on aarch64-darwin
- [x] 1.2 Declare `flake.lib.sandboxSetupProfiles` for claude-sandbox and antigravity — verify: the `claude-sandbox-setup-script` check builds, and fails evaluation when an entry's directory differs from its home configuration

## 2. Profile

- [x] 2.1 Add `flake.users.antigravity` under `modules/home/users/antigravity/` — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".activationPackage.drvPath`
- [x] 2.2 Keep claude-sandbox's activation package unchanged — verify: its drvPath, evaluated before and after, is identical
- [x] 2.3 Add `home-manager-antigravity` and `package-sandbox-setup` size classes and the home configuration name — verify: build `checks.{x86_64-linux,aarch64-darwin}.test-size-classes` and `checks.x86_64-linux.structure-home-configurations`

## 3. Install step

- [x] 3.1 Add the Makefile's `sandbox-bootstrap` target and `.agents/environment.json` (`make sandbox-bootstrap || true`) — verify: `make -n sandbox-bootstrap` runs nothing; a run with a stub `nix` that prints three lines a second apart and exits 3 streams them to the terminal and `install.log`, and `make sandbox-bootstrap || true` exits 0; a stub installer's lines reach `install.log` and its failure status is the target's; `jq -e 'keys == ["install"]'`; the check holds the recipe's `nix run` command to `lib/caches.nix`, its `/etc/environment` step, and the install command to its exact value
- [x] 3.2 Track only `.agents/environment.json` — verify: `git check-ignore -v` still ignores `.agents/.context-inputs-sha256`, `.agents/.context-compile-key` and `.agents/skills/`, and not `.agents/environment.json`
- [x] 3.3 Put `/nix/var/nix/profiles/default/bin` on an Antigravity `PATH=` line in the recipe before `sandbox-setup` runs — verify: the recipe against temp copies changes the measured line, leaves an updated line and a double-quoted Ubuntu line alone, and a second run changes nothing; `sandbox-setup`'s rewrite of each result gives its own order and is then a no-op

## 4. Profile selection and the platform's gh

- [x] 4.1 Select the profile by `SANDBOX_PROFILE`, else `antigravity` where `/opt/antigravity/bin` exists, falling back to the invoking user's name, with no `root` mapping — verify: `sandbox-setup` run with `SANDBOX_PROFILE=nonesuch` and with none as a user with no profile prints the known-profiles line, exits 0 and creates no file; the generated `claude-sandbox-setup` script is byte-identical to the previous one
- [x] 4.2 Keep `/opt/antigravity/bin` first in the last `PATH=` line from `sandbox-setup`, for profiles whose `etcEnvironmentPath` is true, accepting bare, double- and single-quoted values and moving the Nix directories an earlier install step put first — verify: `update_etc_environment` over each form, rerun on its own output, changes nothing the second time; on a file neither writable nor writable through `sudo`, it prints one line, leaves the file unchanged and returns 0
- [x] 4.3 Disable the profile's gh git credential helper and create a writable `~/.gitconfig` for the platform's launcher — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".config.programs.gh.gitCredentialHelper.enable` is `false`
- [x] 4.4 Hold the install command and the recipe's `nix run` command in the `claude-sandbox-setup-script` check — verify: the check builds on x86_64-linux

## 5. Integration Verification

- [ ] 5.1 After the change lands and nixbot publishes `home-manager-antigravity`, start an Antigravity conversation on the repository — verify: `~/.local/state/sandbox-bootstrap/install.log` shows `sandbox-setup: setting up profile antigravity as antigravity` and the `/etc/environment` line, `setup.log` has a `mode=tracked` marker with `activate=0`, `report.json` lists the profile's files, `command -v gh` in an agent command prints `/opt/antigravity/bin/gh`, and `gh auth status` prints no `could not lock config file` error and leaves `credential.helper` in `~/.gitconfig`
- [ ] 5.2 Record whether the agent sees `~/.gemini/GEMINI.md` and the skills manifest (A619), and whether the install reran in a second conversation (A616)
