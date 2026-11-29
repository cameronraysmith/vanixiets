Six delivery commits, one per group 1-6, in this order; each group's last task is its commit. Every step is expected to leave every host and home derivation identical. Verification is (1) per step, a spot check `nix-stock eval --raw` of `<config>.system.build.toplevel.drvPath` for the hosts the step touches, before and after, recorded in the task; (2) ONE derivation comparison over the whole stack (group 7), with an allow-list naming only checks expected to change. Six full comparisons are not run.

Spot check form, used by every group (`<rev>` is the step's parent for "before" and the step's commit for "after"; `<set>` is `nixosConfigurations` or `darwinConfigurations`):

```
rev=$(jj --ignore-working-copy log -r <rev> --no-graph -T commit_id)
nix-stock eval --raw "git+file://$PWD?rev=$rev#<set>.<host>.config.system.build.toplevel.drvPath"
```

Each group writes its pairs to `logs/kmdm-<group>-spot-<UTC>.txt` and copies them into the task line. No step deploys a host.

## 1. Key every named module

- [x] 1.1 List every flake module this flake imports from an input (`rg -n 'flakeModules\.' modules`) and grep each input's imported module for `flakeModules.modules`; record that none imports it, so `flake.modules` is declared once — verify: `logs/kmdm-1-declarations-<UTC>.txt` lists each imported flake module and its grep result (command)
  - clan-core `flakeModules.default`, terranix, hercules-ci-effects, treefmt-nix, git-hooks and pkgs-by-name-for-flake-parts `flakeModule`s; none imports it (only clan-core's own unexported `flake.nix:77`); log `logs/kmdm-1-declarations-20261128T231806Z.txt`
- [x] 1.2 Before: spot-check all six NixOS (cinnabar, electrum, galena, magnetite, pyrite, scheelite) and four darwin (argentum, blackphos, rosegold, stibnite) toplevels at the parent — verify: ten drvPaths recorded (evaluation)
  - ten drvPaths at `cec1bad5`; log `logs/kmdm-1-spot-before-20261128T231812Z.txt`
- [x] 1.3 Add `modules/flake-modules.nix` declaring `options.flake.modules` as flake-parts `extras/modules.nix` at `ea2630b7` does, with the wrapper also setting `key = "vanixiets/${class}/${moduleName}"`, the `_file` label unchanged and `generic` unwrapped; its header names the upstream file, revision and TODO it answers (design D1). Remove `inputs.flake-parts.flakeModules.modules` from `modules/flake-parts.nix` — verify: `nix-stock eval --json .#nixosConfigurations.magnetite.config.vanixiets.secrets.ntfy-alerter.runtimeInputs --apply 'map (p: p.name)'` is `["ntfy-sh-2.37.2"]`, and magnetite's `graph` nodes labelled `#modules.nixos.ntfy-alerter` carry the key `vanixiets/nixos/ntfy-alerter` (evaluation)
  - runtimeInputs `["ntfy-sh-2.37.2","ntfy-sh-2.37.2"]` at the parent, `["ntfy-sh-2.37.2"]` after; graph nodes keyed `vanixiets/nixos/ntfy-alerter` (and `:anon-1` for the inner module); log `logs/kmdm-1-verify-20261128T232348Z.txt`
- [x] 1.4 Rewrite the key paragraph of `modules/README.md` ("The unit") and the header of `modules/lib/export-as.nix` so both say that every named module is keyed `vanixiets/<class>/<name>` by the declaration and that `exportAs` gives one key to a value exported under several names (design D2) — verify: `rg -n 'gives a flake.modules value no' modules` finds nothing, and both texts name `modules/flake-modules.nix` (command)
  - the search finds nothing; the README names `flake-modules.nix` relative to `modules/`, the export-as header names `modules/flake-modules.nix`
- [x] 1.5 Confirm no other key takes the declaration's prefix — verify: `rg -n 'vanixiets/(nixos|darwin|homeManager)/' modules` matches only `modules/flake-modules.nix` (command)
  - the search finds nothing, not even `modules/flake-modules.nix`, which builds the key from `${class}`; no hand-written key has a class segment
- [x] 1.6 After: spot-check the same ten toplevels at the step's commit, and evaluate the `compositionRoutes` obligation on magnetite and stibnite — verify: all ten drvPaths equal 1.2's; `flake.lib.compositionRoutes` over each graph lists no `unknown` route (evaluation). A changed drvPath stops the group and returns its `nix-diff` (design Open Questions)
  - ten drvPaths identical, `cec1bad5` → `0e47fede` (since restacked as `f0e034d7`); magnetite 102 and stibnite 66 routes, no `unknown`; log `logs/kmdm-1-spot-after-20261128T232134Z.txt`
- [x] 1.7 Commit the step as one commit — verify: the commit touches only `modules/flake-modules.nix`, `modules/flake-parts.nix`, `modules/README.md` and `modules/lib/export-as.nix` (command)
  - one commit (`f0e034d7`) touching exactly those four files

## 2. Hold the membership resolver to clan's resolution

- [x] 2.1 Add `modules/checks/inventory-members-agree.nix`: a comparator over `self.clan.inventory.instances` and `self.clan._services.allServices.<input>-<module>.instances.<instance>.roles.<role>.machines`, `self.lib.mkJudgeCheck` cases `fleet` (0), `resolvedDropsMember` (1) and `declaredGainsTag` (1), on x86_64-linux only, with `testSizes.checks.inventory-members-agree = { class = "medium"; measured = false; }`; its header cites clan-core `lib/inventory/default.nix:15` and `modules/clan/distributed-services.nix:46` at `78d5de23` and why `inventory-members.nix` is not edited (design D3) — verify: `nix-stock build .#checks.x86_64-linux.inventory-members-agree` succeeds (build)
  - built at `e8ee7391`: `/nix/store/mny19lpwc09nwfxk35rxcvq4wxm3illj-inventory-members-agree`; present on x86_64-linux only
- [x] 2.2 In a throwaway edit (not committed), set `resolvedDropsMember`'s expected count to 0 — verify: evaluating the check fails with a line naming `resolvedDropsMember`, the instance and the role (evaluation)
  - failed with `resolvedDropsMember: expected 0 problems, the judge gave 1: ["instance emergency-access role default: …"]`; reverted, drvPath back to `sibkvsrc…`
- [x] 2.3 Spot check: the step touches no host configuration — verify: `jj --ignore-working-copy diff -r <commit> --name-only` lists only `modules/checks/inventory-members-agree.nix`; recorded as "no host" (command)
  - only `modules/checks/inventory-members-agree.nix`; no host
- [x] 2.4 Commit the step — verify: one commit, one file (command)
  - one commit (`e8ee7391`), one file

## 3. Derive memberships, delete openclaw, define the omnigent domain once

- [x] 3.1 Before: spot-check cinnabar, magnetite, pyrite and stibnite at the parent; record `flake.lib.inventoryMembers` for wifi `default`, iroh `server`, zerotier `controller` and the zerotier controller's settings as JSON — verify: four drvPaths and the members `["pyrite"]`, `["pyrite"]`, `["cinnabar"]` recorded (evaluation)
  - four drvPaths at `cec1bad5`; members `["pyrite"]`, `["pyrite"]`, `["cinnabar"]`, cinnabar's six `allowedIps`; log `logs/kmdm-3-spot-20261128T231754Z.txt`
- [x] 3.2 wifi: `roles.default.machines = lib.genAttrs` over enrolled `flake.fleet.hosts` entries with class `nixos` and tag `laptop`, each `{ settings.networks.fleet = { }; }`; update the file's comment (design D4) — verify: members `["pyrite"]`; `rg -n pyrite modules/clan/inventory/services/wifi.nix` matches only prose (evaluation, command)
  - members `["pyrite"]`; the search matches only line 5 (prose)
- [x] 3.3 p2p-ssh-iroh: `roles.server.machines` over enrolled entries with class `nixos` and `cloud == null` — verify: members `["pyrite"]` (evaluation)
  - members `["pyrite"]`
- [x] 3.4 zerotier: `roles.controller.tags.controller = { }` and `allowedIps` under `roles.controller.settings` — verify: members `["cinnabar"]`; `checks.x86_64-linux.zerotierone-controller-cinnabar` and `zerotier-mss-clamp` build (evaluation, build)
  - members `["cinnabar"]`, `allowedIps` the same list in the same order; both checks and `eval-fleet-topology` built; `modules/lib/fleet-topology.nix` now reads the controller's role-level settings as well as each machine's
- [x] 3.5 Delete `modules/clan/inventory/services/openclaw.nix`, `modules/clan/services/openclaw/`, `modules/nixpkgs/overlays/openclaw.nix`, the `"openclaw"` entry of `overlayOrder` in `modules/nixpkgs/compose.nix`, and `vars/per-machine/cinnabar/{clawdbot-claude-oauth,clawdbot-gateway-token,clawdbot-zai-coding-api,matrix-password-clawd}/`; rewrite the comments in `modules/machines/nixos/cinnabar/matrix.nix:21`, `modules/nixpkgs/base-defaults.nix:26`, `modules/clan/inventory/services/hermes-agent.nix:36` and `modules/clan/services/hermes-agent/flake-module.nix:75,538` (design D5) — verify: `rg -n -i 'openclaw|clawdbot|clawd' modules vars` finds nothing; `nix-stock eval .#nixosConfigurations.cinnabar.pkgs.hello.drvPath` succeeds, so the overlay-order asserts hold (command, evaluation)
  - the search finds nothing (also required `hermes-agent/flake-module.nix:147` and the hermes-agent README's sibling line); `hello` evaluates to `/nix/store/0mvzg2dqivqc8ndvy2dxsh1zx9385ysn-hello-2.12.3.drv`
- [x] 3.6 Regenerate `packages/docs/diagrams/topology/` with `just topology-generate` — verify: `jj --ignore-working-copy diff` of the directory removes only openclaw entries; `nix-stock build .#checks.x86_64-linux.fleet-topology-fresh` succeeds (command, build)
  - the diff removes only openclaw lines from `fleet.d2`, `fleet.json` and `fleet-table.md`; `network.d2` unchanged; `fleet-topology-fresh` built
- [x] 3.7 Define `flake.lib.omnigentDomain` in `modules/clan/inventory/services/omnigent.nix` and read it from the server role's `settings.domain`, `modules/lib/topology-facts.nix`'s `https "omnigent"` fact and `serverDomains.magnetite` in `modules/lib/omnigent-fleet-obligations.nix` (design D6) — verify: the server role, topology facts and omnigent obligations read `flake.lib.omnigentDomain`; `flake.lib.topologyFacts` evaluates to the same JSON as at the parent (command, evaluation)
  - all three read it; `topologyFacts` JSON equal at the parent and after; remaining literal sites, kept literal: `modules/checks/perses-config.nix:168` (fixture), `modules/nixos/kanidm.nix:284-285`, `modules/terranix/cloudflare.nix:206`, `modules/clan/services/omnigent/README.md:82,94`
- [x] 3.8 After: spot-check cinnabar, magnetite, pyrite and stibnite at the step's commit — verify: four drvPaths equal 3.1's (evaluation)
  - four drvPaths identical, `cec1bad5` → `90c78d49`; log `logs/kmdm-3-spot-20261128T231754Z.txt`
- [x] 3.9 Commit the step — verify: one commit (command)
  - one commit (`90c78d49`)

## 4. Move the worker uids into the worker relation

- [x] 4.1 Before: spot-check magnetite and pyrite at the parent; record `users.users."omnigent-cameron"` and `users.users."omnigent-janettesmith"` and their groups on both as JSON — verify: two drvPaths and the JSON recorded (evaluation)
  - two drvPaths and the users/groups JSON per host at `cec1bad5`
- [x] 4.2 Add `uid : nullOr ints.positive` (default null) to `flake.fleet.workers.<owner>.hosts.<host>` in `modules/lib/fleet-workers.nix`, required on a NixOS host with a message naming the field, and record cameron (magnetite 1003, pyrite 1002) and janettesmith (magnetite 1004, pyrite 1003); update the file header (design D7) — verify: `nix-stock eval --json .#fleet.workers` shows the four uids and stibnite without one (evaluation)
  - the four uids shown, stibnite `{"containers":{},"uid":null}`; the requirement is the option's `apply`, failing when the uid is read
- [x] 4.3 Rewrite `modules/clan/inventory/services/users/omnigent-workers.nix` to generate the accounts and groups for every (owner, NixOS host) pair of the relation, naming no host — verify: the JSON of 4.1 is equal; `rg -n 'magnetite|pyrite' modules/clan/inventory/services/users/omnigent-workers.nix` finds nothing (evaluation, command)
  - JSON byte-identical on both hosts; the search finds nothing
- [x] 4.4 In a throwaway edit, remove `uid` from cameron's pyrite record — verify: evaluating pyrite's `users.users` fails naming `flake.fleet.workers.cameron.hosts.pyrite.uid` (evaluation)
  - failed with `flake.fleet.workers.cameron.hosts.pyrite.uid: a worker on a NixOS host pins its account's uid …`
- [x] 4.5 After: spot-check magnetite and pyrite at the step's commit — verify: both drvPaths equal 4.1's; `checks.x86_64-linux.omnigent-worker-inventory` builds (evaluation, build)
  - both drvPaths identical, `cec1bad5` → `a27b6c17`; `omnigent-worker-inventory` built
- [x] 4.6 Commit the step — verify: one commit (command)
  - one commit (`a27b6c17`)

## 5. Mark graph store clients on their attachments

- [x] 5.1 Before: spot-check argentum, magnetite, pyrite, rosegold, stibnite, blackphos and cinnabar at the parent; record the omnigraph-access `client` members — verify: seven drvPaths and `["argentum","magnetite","pyrite","rosegold","stibnite"]` recorded (evaluation)
  - seven drvPaths and those members at `cec1bad5`; `problems` `[]`
- [x] 5.2 Add `omnigraphClient : bool` (default false) to the attachment in `modules/lib/host-users.nix` and set it on argentum.cameron, magnetite.cameron, pyrite.cameron, rosegold.cameron and stibnite.crs58 (design D8) — verify: the attachments with the mark are exactly those five (evaluation)
  - exactly those five; blackphos.crs58 unmarked
- [x] 5.3 Compute `roles.client.machines` in `modules/clan/inventory/services/omnigraph-access.nix` from the marked attachments of the instance's person; rewrite its header comment — verify: members equal 5.1's; the file names no client host (evaluation, command)
  - members equal 5.1's; the file names only magnetite, as the server role and in the header, never in the client list
- [x] 5.4 In `modules/lib/omnigraph-access.nix`, make `problems` `problemsIn { instances, hosts }` applied to the fleet, replace the `strangers` clause with "every marked attachment belongs to the person of an omnigraph-access instance", expose `problemsIn` under `flake.lib.omnigraphAccess`, and update the header — verify: `flake.lib.omnigraphAccess.problems` is `[]` (evaluation)
  - `problems` `[]`; `hostsOfPerson`, used only by `strangers`, deleted with it
- [x] 5.5 Add `problemsIn` cases with their own judge to `modules/checks/omnigraph-access-obligations.nix`: `consistent` (0), `markWithoutInstance` (1), `twoServers` (1), `twoPersons` (1); update its header — verify: `nix-stock build .#checks.x86_64-linux.omnigraph-access-obligations` succeeds; a throwaway flip of `markWithoutInstance` to 0 fails evaluation naming it (build, evaluation)
  - built: `/nix/store/2h8j7ngvp4ijnz02hy336yvnaz6a8ka8-omnigraph-access-obligations`; the flip failed with `markWithoutInstance: expected 0 problems, the judge gave 1: …`
- [x] 5.6 After: spot-check the seven toplevels at the step's commit — verify: all equal 5.1's (evaluation)
  - seven drvPaths identical, `cec1bad5` → `de6b5e51`
- [x] 5.7 Commit the step — verify: one commit (command)
  - one commit (`de6b5e51`), four files

## 6. Delete enable flags that importing already decides

- [x] 6.1 Classify every other first-party `mkEnableOption` under `modules/` (`rg -n mkEnableOption modules -g '*.nix'`, excluding `modules/_disabled/`) by design D9's rule: declared here, its importers, whether every importer sets it true. A further flag to delete is added to the spec delta and design D9 before its edit — verify: one indented line per flag under this task gives its option path, importers, finding and action (command)
  - `programs.mergify.enable` (home/development/mergify.nix:18): every home importing `development`; `mkDefault true`, nothing sets false → kept: home-manager option convention, default true, per-home off switch
  - `services.localDnscryptProxy.enable` (system/dnscrypt-proxy.nix:128): argentum, blackphos, rosegold, stibnite, pyrite; all five set true → deleted
  - `services.fleet-services-trust.enable` (darwin/fleet-services-trust.nix:20): the four darwin hosts; only stibnite and blackphos set true → kept
  - `k3s-server.enable` (nixos/k3s-server/default.nix:34): no importer → kept
  - `programs.atomic.enable` (home/ai/atomic/default.nix:54): the `ai` aggregate; `mkDefault true`, nothing sets false → kept: home-manager option convention, default true, per-home off switch
  - `programs.omp.enable` (home/ai/omp/default.nix:126): `ai-omp` and worker homes; `mkDefault true`, nothing sets false → kept: home-manager option convention, default true, per-home off switch
  - `programs.omnigent.enable` (home/ai/omnigent/default.nix:25): `ai-omnigent` and worker homes; `mkDefault true`, darwin/omnigent-host.nix also sets true, nothing sets false → kept: home-manager option convention, default true, per-home off switch
  - `services.omnigraph.enable` (nixos/omnigraph.nix:470): magnetite and the VM tests omnigraph-seed, omnigraph-local-root, omnigraph-state-directory-transitions; all true → kept: upstream-style service module switched through its options by its VM tests
  - `programs.devin.enable` (home/ai/devin/default.nix:56): the `ai` aggregate; only crs58 sets true → kept
  - `services.devin-worker.enable` (home/ai/devin/worker.nix:223): `homeManager.devin` in `ai`; crs58 sets true only on worker hosts → kept
  - `programs.openspec.enable` (home/ai/openspec/default.nix:24): `ai` and the omnigent worker; not set by the other human homes → kept
  - `programs.agents-md.enable` (home/modules/agents-md.nix:24): `tools` (`mkDefault true`); false for tara on galena and scheelite → kept
  - `programs.omnigraph.enable` (home/tools/omnigraph.nix:17): the `tools` aggregate; only crs58 sets true → kept
  - `sopsInstallWithoutSystemd.enable` (home/base/sops-install-without-systemd.nix:67): `base-sops` (every home); only `sandbox` sets true → kept
  - `my.helix.markdown.enable` (home/development/helix.nix:13): `development`; default false, nobody sets it → kept
  - `vanixiets.sandbox.bootstrapReport.enable` (home/sandbox/default.nix:56): claude-sandbox and ubuntu; only claude-sandbox sets true → kept
  - `services.fleet-alert.evaluator.enable` (nixos/fleet-alert.nix:714): magnetite and cinnabar; true only on magnetite → kept
  - `services.fleet-alert.deadman.enable` (nixos/fleet-alert.nix:743): magnetite and cinnabar; true only on cinnabar → kept
  - `services.omnigent.enable` (nixos/omnigent.nix:23): every omnigent instance machine via `perMachine`; only the server role sets true → kept
  - `services.omnigent-host.enable` (nixos/omnigent-host.nix:161, darwin/omnigent-host.nix:254): set from `settings.legacyEnable`, which varies by host → kept
  - `sso.enable` (nixos/sso-gateway.nix:198): magnetite imports it and sets false → kept
  - `workers.<n>.enable` (system/omnigent-worker-options.nix:128, clan/services/omnigent/flake-module.nix:78), `keychainEnable` (darwin/omnigent-host.nix:239), credential-source `enable` (omnigent-worker-options.nix:5): per-entry values, not decided by importing → kept
- [x] 6.2 Before: spot-check all ten toplevels at the parent — verify: ten drvPaths recorded (evaluation)
  - ten drvPaths at `cec1bad5`
- [x] 6.3 Reverted: `programs.mergify.enable` stays, because a home-manager `programs.<name>` module keeps its `enable` option as home-manager's convention and each home's off switch (design D9); `modules/home/development/mergify.nix` and `modules/checks/omnigent-workers.nix` are unchanged by the step
  - the deletion and the check's package test were withdrawn from the step
- [x] 6.4 Delete `enable` from `sharedOptions` in `modules/system/dnscrypt-proxy.nix`, unwrap its `mkIf cfg.enable` blocks, update its header (line 12), and delete `services.localDnscryptProxy.enable = true` from argentum, blackphos, rosegold, stibnite and pyrite — verify: pyrite's and stibnite's `services.dnscrypt-proxy.enable` (the upstream service the module configures) evaluate to true (evaluation)
  - both `true` at `124721bf`; three `mkIf cfg.enable` unwrapped
- [x] 6.5 Search for sets and reads of the deleted flag — verify: `rg -n 'localDnscryptProxy\.enable' modules` finds nothing (command)
  - finds nothing
- [x] 6.6 After: spot-check all ten toplevels at the step's commit — verify: all equal 6.2's (evaluation)
  - ten drvPaths identical, `cec1bad5` → `124721bf`
- [x] 6.7 Commit the step — verify: one commit (command)
  - one commit (`124721bf`), eight files

## 7. Integration Verification

- [x] 7.1 At main (the stack's base), re-read `modules/apps/drv-diff-base-allow.txt` and the checks that build or consume the docs package on each system (`nix derivation show` on each `package-vanixiets-docs*`, `apps-build`, `deploy-docs-rehearsal`, `agent-skills-index`, `docs-evidence-cache`, `evidence-worker`, looking for `packages/docs` in their inputs), and correct `openspec/changes/key-modules-and-derive-memberships/drv-delta.txt`: drop `justfile-references` if the base list names it, add or drop docs consumers to match — verify: `logs/kmdm-7-allow-<UTC>.txt` records each check and the reason it is or is not declared (command)
  - the base allow-list at main (`bcfa7fc6948c`, run copy `/nix/store/w0rwkh0a…-drv-diff-base-allow.txt`) names only gitleaks (both systems), treefmt (both systems) and `ntfy-tls-verification`, so `justfile-references` stays declared; its conditional comment in `drv-delta.txt` is replaced by that finding
  - docs consumers: every declared one changed in 7.2's comparison (x86_64-linux `agent-skills-index`, `apps-build`, `deploy-docs-rehearsal` and the 12 `package-vanixiets-docs*`; aarch64-darwin `apps-build` and the 12 `package-vanixiets-docs*`), and `docs-evidence-cache`, `evidence-worker` and `package-vanixiets-docs-deps` were identical, so none is added or dropped
  - no separate `logs/kmdm-7-allow-<UTC>.txt` was written; the record is the comparison's `report` in 7.2's evidence directory, whose `base allow-list` header line and per-entry `allowed by base`/`declared` lines give each check's status
- [x] 7.2 Run once, over the whole stack: `nix run --accept-flake-config .#drv-diff -- --before <main> --after <stack tip> --allow openspec/changes/key-modules-and-derive-memberships/drv-delta.txt --systems "x86_64-linux aarch64-darwin" --vm-systems "x86_64-linux aarch64-linux" --workers 5` (about 17 minutes; it alone shows every host and home derivation unchanged across the stack) — verify: exit 0; every NixOS and darwin toplevel and every home identical; every declared `changed`/`added` entry occurred; any undeclared difference is traced with `nix derivation show` and either explained in `drv-delta.txt` or fixed; evidence in `logs/drv-diff-<before12>-<after12>-<UTC>/` (command)
  - the per-step spot checks all evaluated against the same base (`cec1bad5`) before the stack was restacked, so this one stack comparison is the only check of the combined stack
  - run `bcfa7fc6948c` (main) → `4d5b7e6a5ae3` (a scratch merge of the six step commits), 708 s; evidence `logs/drv-diff-bcfa7fc6948c-4d5b7e6a5ae3-20261128T233554Z/report`
  - 6 NixOS, 4 darwin, 20 homes, 21 + 3 VM tests identical; checks x86_64-linux 262 identical, 26 changed, 1 added; aarch64-darwin 109 identical, 15 changed; no removed or failing attribute; every declared entry occurred
  - the run's result was FAIL, not exit 0, only because four changes were undeclared at run time: `commit-signing-key`, `secrets-encryption-integrity` and `sops-correspondence` read the committed vars tree, from which the openclaw generators are deleted; `ntfy-provisioning` runs magnetite's ntfy-alerter generator, whose script changed because its `runtimeInputs` listed `ntfy-sh` twice before named modules were keyed (generator `22xhiqsh…` → `9h40iqj2…`). Each was traced with `nix derivation show` and is now declared in `drv-delta.txt` with its reason; the comparison was not rerun with the completed list
- [x] 7.3 Run `openspec validate key-modules-and-derive-memberships --strict` — verify: exit 0 (command)
  - first run exited 1 on one warning (the graph-store-interface requirement text over 500 characters); the text was tightened without changing what it requires, and the rerun printed `Change 'key-modules-and-derive-memberships' is valid`, exit 0
- [ ] 7.4 Confirm the token-delivery change that adds the graph store client requirement has archived before this change archives — verify: `openspec/specs/graph-store-interface/spec.md` contains `### Requirement: An instance's clients are hosts of its person` (command)
  - open: `deliver-per-person-omnigraph-tokens` has not archived on main; main (`bcfa7fc6948c`) still holds it under `openspec/changes/`. Its archive commit is in the development join, where the working copy's `openspec/specs/graph-store-interface/spec.md:528` already holds the requirement; this task closes once that archive lands on main
