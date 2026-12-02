## 1. Evidence before any change

- [ ] 1.1 Confirm the keyboard-mapping test on runner has ended, then repeat A560's and A561's readings on stibnite, read-only — verify: outputs saved outside the repository, dated; equal to A560 and A561 or the differences recorded in design.md
- [ ] 1.2 Record the parent revision's drvPaths of every darwin toplevel and every home `activationPackage` — verify: `just nix drv-diff` baseline output saved outside the repository
  - Not done as specified: the four darwin toplevels, the magnetite and cinnabar toplevels and the crs58 (aarch64-darwin, x86_64-linux), raquel and tara homes were compared between the parent and the change, by drvPath; the full baseline is left to 6.3.

## 2. The relation, the aspect and the uid comparison

- [x] 2.1 Add `modules/lib/test-accounts.nix` (option `testAccounts.<a>.uid`, `apply` constraints, `flake.lib.testAccounts`) and stibnite's record `testAccounts.runner.uid = 502` — verify: `nix eval --json .#lib.testAccounts` prints the one record; four throwaway trees (magnetite record, runner also attached, `nobody`, systems narrowed) each fail naming the field and constraint
- [x] 2.2 Add `modules/darwin/test-accounts.nix` with `flake.modules.darwin.test-accounts` (`users.users`, `knownUsers`), import it from `darwin-workstation` — verify: `nix eval --json .#darwinConfigurations.stibnite.config.users.users.runner` shows the specified attribute set; `knownUsers` holds runner; argentum's, rosegold's and blackphos's toplevel drvPaths equal task 1.2's
- [x] 2.3 Add the admin-removal postActivation snippet (`dseditgroup -o checkmember` exit status, then `-o edit -d`) and `activationOrder.testAccounts = 1505` — verify: `nix eval --raw` of stibnite's `postActivation.text` shows the snippet after `fleetServicesTrust` and before the deploy record
- [x] 2.4 Generalise `home-manager-integration.uidPreflight` to render from a new internal `recordedUids` (attachments by default, test accounts added by the aspect, each with its record path); make `checks/darwin-uid-preflight.nix` iterate `recordedUids` — verify: `nix eval --json` of stibnite's `recordedUids` holds crs58 and runner; `nix build .#checks.x86_64-linux.darwin-uid-preflight` passes and its stibnite cases include runner as the mismatched account
- [x] 2.5 Add the SecureToken warning snippet — verify: the text run under a stub `sysadminctl` printing ENABLED prints the warning and exits 0

## 3. The home record and its secrets

- [ ] 3.1 As runner (at runner's desktop session): make `~/.ssh/id_ed25519`, store it in the key store as `sops-runner-user-ssh`, write `ssh-to-age -private-key` of it to `~/.config/sops/age/keys.txt` (0600) — verify: `ssh-to-age < ~/.ssh/id_ed25519.pub` equals the public age key of `keys.txt`; the key store item exists; nothing written inside the repository
  - The key was generated outside runner's session so that the repository could name its public half. Its private half is staged on stibnite at `~crs58/.local/state/vanixiets/runner-user-key/` (directory 0700, `id_ed25519` 0600), outside the repository. runner cannot read crs58's files, so crs58 installs it with sudo, in order: `sudo install -d -o runner -g staff -m 0700 /Users/runner/.ssh /Users/runner/.config /Users/runner/.config/sops /Users/runner/.config/sops/age`, naming every directory so none is left owned by root (`install -d` sets owner and mode only on the directories it is given); `sudo install -o runner -g staff -m 0600 <dir>/id_ed25519 /Users/runner/.ssh/` and `sudo install -o runner -g staff -m 0644 <dir>/id_ed25519.pub /Users/runner/.ssh/`; `ssh-to-age -private-key -i <dir>/id_ed25519 | sudo -u runner tee /Users/runner/.config/sops/age/keys.txt >/dev/null`, then `sudo chmod 0600 /Users/runner/.config/sops/age/keys.txt`; store the key in the key store as `sops-runner-user-ssh`; then delete the staging directory. Only after the deletion are the key's places those the interface spec lists.
- [x] 3.2 Add `modules/home/users/runner/meta.nix`, `default.nix` (secrets, `deploysWithoutScreenSession = true`) and `mac-defaults.nix`; reword `home/users/lib.nix`'s `signingKey` description to allow null for a profile on no clan machine — verify: `nix eval --json '.#homeConfigurations' --apply builtins.attrNames` holds `runner@aarch64-darwin` as runner's only entry; no enabled agent of runner's home has domain `gui`; `nix build .#checks.x86_64-linux.commit-signing-key` passes
- [x] 3.3 `.sops.yaml`: anchor `&runner-user`, the rule, the `admin-user` comment without runner; `checks/sops-correspondence.nix`: `userAnchors.runner-user = "runner"` and the `runnerAnchors` comment distinguishing the key class from the account; create `secrets/home-manager/users/runner/secrets.yaml` with the four canary values via `sops` — verify: `sops -d` as crs58 shows the four keys; the correspondence check builds; a throwaway `*raquel-user` in runner's rule fails it
- [x] 3.4 Update `structure-home-configurations` to 21 names; add `home-manager-runner` to `checks/home.nix`'s aarch64-darwin `testSizes` — verify: `nix build .#checks.x86_64-linux.structure-home-configurations` passes; the test-size completeness check passes
- [x] 3.5 Build runner's home — verify: `nix build '.#homeConfigurations."runner@aarch64-darwin".activationPackage'` succeeds and `checks.aarch64-darwin` lists runner's home check

## 4. The confounder inventory and the test shell

- [x] 4.1 Add `modules/lib/test-account-confounders.nix` with the 22 entries of design D9, row 1's probe showing the untrusted user's ignored `extra-substituters` — verify: `nix eval --json .#lib.testAccountConfounders | jq length` prints 22; every `residual` entry has a probe
- [x] 4.2 Add `pkgs/by-name/test-account-shell` (writeShellApplication, every command in `runtimeInputs` or an absolute macOS path; refuses without the default profile's `nix-daemon.sh` or `ca-bundle.crt`), its `apps/` entry, recipe `test-account-shell *ARGS` in `justfiles/host.just`, and size-class entries — verify: `nix build .#checks.aarch64-darwin.package-test-account-shell` passes with stubbed-identity and missing-profile refusals; `nix build .#checks.x86_64-linux.justfile-entry-points` passes

## 5. Resets

- [x] 5.1 Add `modules/lib/test-account-app-resets.nix` (option, path validation) and `modules/home/mac-defaults/raycast-reset.nix` with keychain service `com.raycast.macos` (A560) — verify: `nix eval --json .#testAccountAppResets.raycast` shows the entry; a throwaway `../crs58/Library` path fails evaluation naming it
- [x] 5.2 Add `pkgs/by-name/test-account-reset` with `app` and `home` modes, its `apps/` entry, recipes `test-account-reset-app app` and `test-account-reset-home`, and size-class entries; its package check runs the six refusals under stubs — verify: `nix build .#checks.aarch64-darwin.package-test-account-reset` passes and each refusal case asserts no stubbed mutator was called

## 6. The obligation

- [x] 6.1 Export `installedOn` from `home/mac-defaults/obligation.nix` as `flake.lib.perUserMacDefaultsObligations.installedOn`; add `flake.lib.testAccountObligations.failures` and `fleetObligations.testAccounts` to `modules/darwin/test-accounts.nix`; add `testAccounts` to `registeredObligations` between `sopsBootInstallObligations` and `zenBrowserObligations` — verify: `nix build .#checks.aarch64-darwin.darwin-{stibnite,argentum,rosegold,blackphos}` pass
- [x] 6.2 Add `modules/checks/test-account-obligations.nix` (`mkJudgeCheck`, fixture plus a mutant of every clause) with its `testSizes.checks` entry beside it — verify: `nix build .#checks.x86_64-linux.test-account-obligations` passes and each mutant yields only its own clause; `per-user-mac-defaults-obligations` still passes
- [ ] 6.3 `just nix drv-diff <parent> <change>` with an allow-list naming only stibnite's toplevel, runner's home, the new packages, apps and checks, `structure-home-configurations`, `darwin-uid-preflight`, the secret-custody check and the four darwin machine checks — verify: passes
  - Not run. The targeted drvPath comparisons change every darwin toplevel and no NixOS toplevel: stibnite's for the account, its activation snippet and its uid comparison, and argentum's, rosegold's and blackphos's once, for the uid comparison's "recorded account" wording; the allow-list therefore also names those three toplevels.

## 7. Deploy and operator actions

- [ ] 7.1 Deploy stibnite; read every alert or notice posted since the deploy started and record each with its cause — verify: `dscl . -read /Users/runner RealName UserShell UniqueID` shows "Test account", `/bin/zsh`, 502; the activation log shows the admin removal and the SecureToken warning; A563 recorded
- [ ] 7.2 Read back runner's authority — verify: `dseditgroup -o checkmember -m runner admin` exits non-zero; `sudo -l -U runner` lists nothing; `id runner` recorded, remaining administrator-only groups listed; an SSH login as runner is refused (A562); A552 recorded
- [ ] 7.3 Operator action: the SecureToken removal per design D5, preconditions first — verify: `sysadminctl -secureTokenStatus runner` DISABLED and crs58 ENABLED; `sudo fdesetup list` and `diskutil apfs listUsers /` show only crs58; the next stibnite deploy prints no warning; A553 recorded
- [ ] 7.4 At runner's next login after 7.3 — verify: `sysadminctl -secureTokenStatus runner` still DISABLED; A554 recorded

## 8. runner's own activation and the procedures

- [ ] 8.1 From crs58, `sudo -iu runner`, with runner logged out of the desktop: `nix run .#test-account-reset -- home` in crs58's checkout, then the test shell, then `nix run .#home -- runner .` inside it — verify: the reset listed no refused entry or the refused ones were removed by hand first; the activation created a home-manager generation with no `sudo` prompt and no clobber error; `ls "$(getconf DARWIN_USER_TEMP_DIR)/secrets.d"` lists the four secrets; A566 recorded
- [ ] 8.2 In the test shell, `--report` and `-c 'echo $PATH'` — verify: the PATH holds no `/run/current-system/sw/bin`, `/etc/profiles/per-user` or `/opt/homebrew/bin`; every residual row prints its probe output
- [ ] 8.3 Log runner in, first-launch Raycast and change a Raycast setting in Raycast, log out; `nix run .#test-account-reset -- app raycast`; activate runner's home again; log in and first-launch Raycast — verify: the reset printed each removal; after the activation `defaults read com.raycast.macos SkipInitialSetup` is 1 again; the second first launch shows the seeded settings and not the setting changed in the first use; A556 recorded for Raycast
- [ ] 8.4 With runner logged in, run the reset; as crs58, run it — verify: the first refuses naming the session, the second refuses naming crs58
- [ ] 8.5 Restart stibnite and read runner's `user`-domain agents before any activation — verify: `launchctl print user/502` lists none of its home's agents; A565 recorded
- [ ] 8.6 Logged out, run the whole-home reset again, then log in — verify: the home holds only the stock folders and the keep-list before login; login succeeds with a fresh keychain; A557 recorded

## 9. Documentation

- [x] 9.1 `modules/README.md`: the "Test account on a Mac" row in "Where an addition goes" and a paragraph in "Accounts and workers on a host" — verify: read in the rendered diff
- [x] 9.2 `modules/home/README.md`: 21 standalone homes, runner's profile, line 44 reworded (a standalone home may take `mac-defaults` through `aggregates`; `perUserMacDefaults` judges attached homes only); `nix-builders.nix:16`'s comment names runner as the test account — verify: read in the rendered diff; `rg -n '20 standalone homes|standalone homes and Omnigent worker homes do not take it' modules` finds nothing

## 10. Close-out

- [ ] 10.1 List the conditional branches this change adds (the SecureToken warning, the admin-removal test) and remove any that can no longer apply after 7.2 and 7.3 — verify: the decision recorded in design.md; the warning kept only for a recreated account
  - Waits on 7.2 and 7.3. Deploying argentum, rosegold and blackphos once changes only their uid comparison's wording.

## 11. Integration Verification

- [ ] 11.1 Verify the test account is declared, unprivileged and outside the integration on the delivered host — verify: the read-backs of 7.1–7.4 and `darwin-stibnite` built with the obligation
- [ ] 11.2 Verify a standalone home on stibnite behaves as on a borrowed host apart from the reported residuals — verify: 8.1 and 8.2 together, the report attached to the test record
- [ ] 11.3 Verify the guard bites in the real tree — verify: a throwaway attachment `stibnite.users.runner` fails evaluation naming `testAccounts.runner`, and a throwaway `nix.settings.trusted-users = [ "@staff" ]` fails `darwin-stibnite` with a `testAccounts:` line
  - Shown so far outside the real tree only: the relation module evaluated with runner also attached fails naming `flake.fleet.hosts.stibnite.testAccounts.runner`, and the `staffTrusted` fixture of `test-account-obligations` yields the clause-3 line.
