## 1. Answers and vocabulary

- [ ] 1.1 Record the operator's answers to Q1-Q9 in `design.md`, revise the decisions they change, and add the `world-assumptions` delta: the five designation rows and the assumptions in §World assumptions, numbered after the highest assumption on `main` at that time, each with its violation scenario. — verify: every content noun in `specs/fleet-convergence/spec.md` resolves to a row on `main` or in the delta (verify §8 designation lint); `openspec validate converge-fleet-to-main-by-pull --strict` passes
- [ ] 1.2 Write the Gate 1 modality table (requirement, capability, stratum, modality, witness) in `design.md`, and have the operator approve it. — verify: one row per requirement in both delta specs; the approval recorded with its date

## 2. Regulators, red first (D5, D10)

- [ ] 2.1 Add `flake.lib.fleetConvergence` (`modules/lib/fleet-convergence.nix`): `hosts` (the deployer's targets without magnetite), `waves`, `signer` (null until 3.1), the obligation judge `failures`, registered under `fleetObligations`, and `problems` for the wave list. Assert `problems == [ ]` in `modules/checks/machines.nix`. — verify: `nix eval .#lib.fleetConvergence.hosts` prints `argentum cinnabar pyrite rosegold`; with the module from 4.1 absent, `nixos-pyrite` fails naming `fleetConvergence` (red)
- [ ] 2.2 Add `checks.x86_64-linux.fleet-convergence-obligations` over fixtures. Mutants: comin on magnetite, a host in two waves, a host in none, `configurationRevision` set, `max-jobs` not 0, a second allowed signer, a GPG key, a second remote, the confirmer not manual, an unwrapped `nix` on a NixOS host. — verify: `nix build` on magnetite; each mutant yields exactly one problem naming its host
- [ ] 2.3 Write `fleet-converge-gate` as a pure decision over deploy record lines, commit trailers and host facts, with a thin runner. Add `checks.x86_64-linux.fleet-converge-gate` with the fixtures in the interface spec. — verify: `nix build` on magnetite; the accepting fixture accepts and each mutant refuses with its reason

## 3. The vetted pointer (D2, D3, D11)

- [ ] 3.1 HOST STEP: generate the deploy signing key, enter it as `DEPLOY_SIGNING_KEY` (`flake.lib.vanixietsEffectSecrets`), commit its public half to `flake.lib.fleetConvergence.signer`, and deploy magnetite so nixbot's secrets file carries it. — verify: `nix eval .#lib.fleetConvergence.signer` prints the public key; the effect's secret export fails on a fixture without the secret (`checks.effects-interpreter`); every alert since the deploy started is recorded with its cause
- [ ] 3.2 Write the `advance-deploy` program and `checks.advance-deploy-rehearsal` (forward, backward refused, `Needs-Push` trailer, unsigned refused by a comin-equivalent verifier). Declare the effect in `effects.nix`, and make `flake.herculesCI` evaluation fail when another effect names `DEPLOY_SIGNING_KEY`. — verify: rehearsal built on magnetite; `nix eval` of a mutant effect list fails naming the effect
- [ ] 3.3 HOST STEP: create the GitHub ruleset on `deploy` (push by the App only, no force push, no deletion) and record its settings. — verify: `gh api repos/cameronraysmith/vanixiets/rulesets` shows it; a push to `deploy` with the operator's credentials is refused
- [ ] 3.4 After the effect lands, observe two `main` pushes. — verify: `deploy` advances twice; each head has `main`'s tree (`git rev-parse <deploy>^{tree} <main>^{tree}` equal), the expected parents and `Main:` trailer, and `git verify-commit` accepts it against the allowed-signers file; the effect started only after every build of that push succeeded, read from nixbot's build page; every machine check's output of that build is in the binary cache (`nix path-info --store https://cache.scientistexperience.net`), which observes the cache-before-effects assumption

## 4. The host agent, observe-only (D4, D13)

- [ ] 4.1 Add the `comin` flake input and `modules/system/fleet-convergence.nix` (NixOS and darwin, imported by every base, acting on `flake.lib.fleetConvergence.hosts`). It sets D4's settings and leaves the gate disabled, so the confirmer never accepts. On NixOS, comin's `PATH` starts with the lock-wrapped evaluator. — verify: every machine check evaluates and 2.1's obligation passes on the converging hosts
- [ ] 4.2 HOST STEP: on pyrite, check that comin's build honours `max-jobs = 0`: point a scratch comin at a fixture branch whose toplevel has one uncached derivation. — verify: comin's build fails naming the missing path and nothing is built (`nix log` has no entry for it); if the daemon builds it, switch D4 to the `buildConfirmer` cache gate before continuing
- [ ] 4.3 HOST STEP: push-deploy pyrite, cinnabar and rosegold with comin observe-only, one at a time. — verify, on each: comin fetches `deploy`, reports the signature by `deploy@vanixiets`, evaluates, and substitutes the toplevel with nothing built; the evaluation's peak memory read from the unit's `memory.peak` (NixOS) or `footprint` (darwin) is recorded; the generation stays pending; every alert since the deploy started is recorded with its cause

## 5. Hold, health and rollback (D6, D7, D9)

- [ ] 5.1 Give `fleet-deploy-watch` a local confirm path, and write `fleet-converge-health`. — verify: `checks.x86_64-linux.fleet-deploy-watch` gains a local-confirm case, which passes; the health script's fixtures cover a pass, a failed unit, a wrong closure and an unreachable cache
- [ ] 5.2 Extend `vmTests.x86_64-linux.fleet-deployer`, or add `vmTests.x86_64-linux.fleet-convergence`, with a local forge, a cache and comin following a fixture `deploy`. Cases: a convergence; a hold blocking it; release and expiry; a backward head refused; a needs-push refused; a failing unit rolled back with a rejected line; a request arriving mid-convergence that waits for comin to go idle. — verify: `nix build` on pyrite (KVM); every case passes
- [ ] 5.3 Confirm with the owner of `delegate-fleet-deploys` that its task for writing and releasing the hold has landed, then enable the gate on pyrite alone. — verify: a deploy through the deployer to pyrite writes one hold line; a vetted commit during the hold leaves pyrite unchanged; after `fleet-deploy release pyrite`, pyrite converges once inactive on AC power; every alert since enablement is recorded with its cause

## 6. Waves, reporting and the alert (D8, D12)

- [ ] 6.1 Write `advance-waves` and its rehearsal: advance after soak, hold on a rejection, skip and report a host silent for 24 h, never move backwards. — verify: rehearsal built on magnetite
- [ ] 6.2 Add the `fleet-converge` posts and the daily held and needs-push list. Add `ConvergenceBehind` to `modules/nixos/fleet-alert/rules.nix` with its replay fixtures. Make `advance-deploy` write the `deploy` head to the telemetry store. — verify: the fleet-alert replay check passes with the four canned cases of the interface spec; `promtool` accepts the rule

## 7. Integration Verification

- [ ] 7.1 With pyrite and cinnabar converging, merge an ordinary pull request that changes both closures. — verify: pyrite converges, soaks, then cinnabar converges; each has a convergence line naming the commit; one post per host on `fleet-converge`; no `ConvergenceBehind`; every alert in the window recorded with its cause
- [ ] 7.2 Merge a pull request that makes a unit fail on pyrite only. — verify: pyrite rolls back within 360 s with a rejected line and a high post; cinnabar never takes that commit; the next good merge reaches both
- [ ] 7.3 Suspend rosegold across two merges, then wake it. — verify: rosegold converges once, to the newer commit, after 30 minutes idle on AC power; its deploy record has one convergence line for the pair
- [ ] 7.4 Darwin pilot, with janettesmith told in advance: enable the gate on rosegold, then argentum after two weeks without an F72-class failure. — verify: each converges at least three times; evaluation memory stays under 3 GiB; console sessions survive; every alert in the window recorded with its cause
- [ ] 7.5 Stop comin on cinnabar across a merge for more than 2 h, with no hold. — verify: `ConvergenceBehind` fires for cinnabar, and resolves after comin restarts and converges

## 8. Close-out

- [ ] 8.1 List the provisioning conditionals (`signer == null`, the observe-only gate switch) and remove those that no longer apply. — verify: `rg -n "signer == null|observeOnly" modules` finds only what still applies, and every machine check evaluates
- [ ] 8.2 Write the operator runbook section beside the deployer's (`packages/docs/src/content/docs/development/operations/`): what converges and when, holds, needs-push, rollbacks, waves, the alert, and taking a host out. — verify: the docs package builds
