## 1. Answers and facts

- [ ] 1.1 Record the operator's answers to Q1-Q10 in `design.md`, revise the decisions and requirements they change, and, if Q9 is accepted, add the `world-assumptions` delta with the four assumptions of §World assumptions numbered after the highest on `main`, each with its violation scenario. — verify: `openspec validate show-deploy-effects-before-activation --strict` passes; every hard stop in the spec matches D10
- [ ] 1.2 Confirm the evaluated facts D1 needs exist for every deployed host: `system.build.sops-nix-manifest` and `sops-nix-users-manifest`, `services.nixbot.enable` (NixOS), `users.users`/`users.groups` (NixOS) and `users.knownUsers`/`knownGroups` (darwin). — verify: one `nix eval --json` per class over a NixOS and a darwin host from a clone at `origin/main` prints each attribute; magnetite alone has `services.nixbot.enable = true`
- [ ] 1.3 Capture fixtures on real hosts, reading only: both manifests and `dry-activate` output from cinnabar, `getent passwd`/`group` from cinnabar, `dscl` account lists and the launchd plist directories of the running system from stibnite, `/api/queue` and nixbot's cgroup process list from magnetite once busy and once idle. Redact nothing that is not a secret value (manifests hold paths, not values). — verify: the files sit under `pkgs/by-name/clan-update-ask/fixtures/`; the idle magnetite process list has exactly one `niks3 push --stdin`; an anonymous `/api/queue` over the socket lists this repository's builds or the answer to Q7 changes

## 2. The comparison, red first (D2-D10)

- [ ] 2.1 Write `test_clan_update_ask.py` over the fixtures for every requirement's scenario, before the comparison exists, the answer rule included (the prompt function fed `y`, `Y`, the host name, another name and end of input, with and without hard stops), and a check `checks.x86_64-linux.clan-update-ask-compare` that runs it, with its `testSizes.checks` entry (`class = "small"; measured = false;`). — verify: `nix build .#checks.x86_64-linux.clan-update-ask-compare` fails on the missing module (red)
- [ ] 2.2 Write the comparison as pure functions from readings to lines and hard stops: secrets (D2), unit actions (D3), launchd jobs (D4), boot artefacts (D5), server kernel (D6), accounts (D7), CI (D9), failed readings and the answer rule (D10). — verify: the check passes on magnetite
- [ ] 2.3 Add a mutant per hard stop and per exclusion to the check: owner ignored, mode ignored, kernel ignored on a server, primary user ignored, a failed reading not raised, `y` accepted under a hard stop, the uploader counted as CI work. — verify: each mutant makes the check fail, naming its case; the unmutated build passes

## 3. The collector and the runner (D1, D8)

- [ ] 3.1 Write the collector, a POSIX `sh` file run on the target with the new system's path: closure manifests, `dry-activate`, boot files and `/run/booted-system`'s kernel, account tables, and on a nixbot host the queue and the cgroup process list; each command checked with `command -v`, printing a named missing-command section. — verify: `shellcheck --shell=sh` passes in the package build; run on cinnabar over ssh it prints every section and `/run/current-system` is unchanged
- [ ] 3.2 Rewrite `pkgs/by-name/clan-update-ask` as `writers.writePython3Bin` wrapped with `clan`, `git`, stock `nix`, `dix` and `openssh`, keeping the clone, `CLAN_NO_COMMIT=1`, the vars check, the build path, the dix fallback and the clone-status warning; update the app's and the recipe's descriptions. — verify: `nix build .#clan-update-ask` passes flake8; `nix run .#clan-update-ask -- cinnabar` answered `n` prints the closure diff, the five readings and `cinnabar not activated`; the working copy's `jj st` is unchanged
- [ ] 3.3 Remove `clan-update-ask.sh` and every reference to it. — verify: `rg -n 'clan-update-ask\.sh'` over the repository outside `openspec/changes/archive/` and `logs/` finds nothing

## 4. Host acceptance

- [ ] 4.1 HOST STEP: with `nix run .#clan-update-ask` from the working copy, answer no on cinnabar, on magnetite while an evaluation runs and while CI is idle, and on stibnite. — verify: magnetite's busy run lists the evaluation and the prompt says CI is busy, its idle run prints CI idle; stibnite's run shows launchd jobs and "does not apply" for boot, and its deploy record gains no entry; each run leaves `/run/current-system` unchanged
- [ ] 4.2 HOST STEP: update cinnabar and magnetite with the tool, answering what the readings warrant, and compare: the units the switch restarted (its journal) against the restart list, and the installed secrets' owner and mode (`stat` under `/run/secrets`) against the new manifest's. — verify: every restarted unit was listed; every secret's owner and mode match the new manifest; every alert posted since each deploy started is recorded with its cause
- [ ] 4.3 HOST STEP: update one Mac with the tool. — verify: every launchd job the activation log reports as created, reloaded or removed was listed; every alert posted since the deploy started is recorded with its cause

## 5. Integration Verification

- [ ] 5.1 After merge, run `just host update-ask cinnabar` (from `origin/main`) and answer `n`. — verify: the pinned recipe prints the readings and the hard-stop summary; `nix build .#checks.x86_64-linux.clan-update-ask-compare` passes on the merged `main`
