## 1. Setup app

- [x] 1.1 Parameterise the setup sidecar by `A`, `L`, `U` and `H` and move it to `modules/apps/sandbox-setup.{nix,sh}`, building `claude-sandbox-setup` and `sandbox-setup` — verify: `nix eval` of both packages' drvPaths; the evaluated `claude-sandbox-setup` text differs from the previous one only by the four assignments, the sidecar's header and the `$H`/`$U` substitutions; both build (shellcheck) on aarch64-darwin
- [x] 1.2 Declare `flake.lib.sandboxSetupProfiles` for claude-sandbox and antigravity — verify: the `claude-sandbox-setup-script` check builds, and fails evaluation when an entry's directory differs from its home configuration

## 2. Profile

- [x] 2.1 Add `flake.users.antigravity` under `modules/home/users/antigravity/` — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".activationPackage.drvPath`
- [x] 2.2 Keep claude-sandbox's activation package unchanged — verify: its drvPath, evaluated before and after, is identical
- [x] 2.3 Add `home-manager-antigravity` and `package-sandbox-setup` size classes and the home configuration name — verify: build `checks.{x86_64-linux,aarch64-darwin}.test-size-classes` and `checks.x86_64-linux.structure-home-configurations`

## 3. Install step

- [x] 3.1 Add `scripts/sandbox-bootstrap.sh` and `.agents/environment.json` — verify: `bash -n`, `shellcheck`, `jq -e 'keys == ["install"]'`; the check holds the shim's `nix run` command to `lib/caches.nix`
- [x] 3.2 Track only `.agents/environment.json` — verify: `git check-ignore -v` still ignores `.agents/.context-inputs-sha256`, `.agents/.context-compile-key` and `.agents/skills/`, and not `.agents/environment.json`

## 4. Profile selection and the platform's gh

- [x] 4.1 Select the profile by `SANDBOX_PROFILE`, falling back to the invoking user's name, with no `root` mapping, and have the shim name `antigravity` where `/opt/antigravity/bin` exists and log a no-profile outcome distinctly — verify: `sandbox-setup` run with `SANDBOX_PROFILE=nonesuch` and with none as a user with no profile prints the known-profiles line and exits 0; the generated `claude-sandbox-setup` script is byte-identical to the previous one
- [x] 4.2 Keep `/opt/antigravity/bin` first in the last `PATH=` line, accepting bare, double- and single-quoted values and moving the Nix directories an earlier shim put first — verify: `update_etc_environment` over each form, rerun on its own output, changes nothing the second time
- [x] 4.3 Disable the profile's gh git credential helper — verify: `nix eval` of `homeConfigurations."antigravity@x86_64-linux".config.programs.gh.gitCredentialHelper.enable` is `false`
- [x] 4.4 Shellcheck the shim and hold its final `exit 0` and no-profile prefix in the `claude-sandbox-setup-script` check — verify: the check builds on x86_64-linux

## 5. Integration Verification

- [ ] 5.1 After the change lands and nixbot publishes `home-manager-antigravity`, start an Antigravity conversation on the repository — verify: `~/.local/state/sandbox-bootstrap/install.log` shows the Nix install and `sandbox-setup exited 0`, `install.log` names `SANDBOX_PROFILE=antigravity`, `setup.log` has a `mode=tracked` marker with `activate=0`, `report.json` lists the profile's files, and `command -v gh` in an agent command prints `/opt/antigravity/bin/gh`
- [ ] 5.2 Record whether the agent sees `~/.gemini/GEMINI.md` and the skills manifest (A619), and whether the install reran in a second conversation (A616)
