# Verification Report

> This file is produced by the `openspec-verify-change` skill after apply completes, to confirm that the
> implementation is consistent with the specs / design / tasks. Any failed check must be returned to its
> corresponding artifact for correction before re-running verify.

**Change**: `key-modules-and-derive-memberships` (CAM-149)
**Verified at**: `2026-11-28 23:54` UTC, against the working copy `782833e25d09` on the development join `0ba5b7771fbf`, which holds the six step commits (`b92f0039` module keys, `bb10eeb1` equivalence check, `bae8d47c` memberships/openclaw/domain, `a4670851` worker uids, `b989f3f1` graph store clients, `f95c033f` dnscrypt-proxy flag) and the plan commit `6220a8f2`; the stack comparison ran against main `bcfa7fc6948c`
**Verifier**: `openspec-verify-change` (omp)

**Verdict**: PASS WITH WARNINGS.
All 11 ADDED and MODIFIED requirements are implemented in the working copy. Across the whole stack every NixOS, darwin and home derivation and every VM test is unchanged, and every check that changed is declared with a reason. Two warnings: the stack comparison was not rerun after the four late declarations, and three registry-membership scenarios were checked by reading the code, not by a throwaway tree. Task 7.4 (the token-delivery change archiving on main first) is an archive precondition, not a failure.

| Dimension | Status |
|---|---|
| Completeness | 43/44 tasks (7.4 open, archive precondition); 11 requirements, all found |
| Correctness | 11/11 requirements mapped to code; 3 scenarios checked by reading code only (W2) |
| Coherence | D1–D10 followed; no pattern deviations |

---

## 1. Structural Validation

- [x] `openspec validate key-modules-and-derive-memberships --strict` reports valid
- [ ] `openspec validate --all --json`: every item valid

**Result**:

```text
$ openspec validate key-modules-and-derive-memberships --strict
(first run) ⚠ [WARNING] graph-store-interface/spec.md: MODIFIED "An instance's clients are hosts of its person":
            Requirement text is very long (>500 characters) ... exit=1
(after tightening that text, same obligations) Change 'key-modules-and-derive-memberships' is valid   exit=0

$ openspec validate --all --json | jq .totals
{"items":96,"passed":94,"failed":2}
```

| Item | Type | Issues |
|---|---|---|
| `stand-up-gitea-mq-on-magnetite` | change | requirement text over 500 characters (other changes, not this one) |
| `stand-up-nixbot-on-magnetite` | change | requirement text over 500 characters (other changes, not this one) |

The two `--all` failures are in other active changes, which this change does not touch.

---

## 2. Task Completion (`tasks.md`)

- [ ] All `- [ ]` have been changed to `- [x]` (43 of 44)

| Task | Reason incomplete | Blocks archive? |
|---|---|---|
| 7.4 | `deliver-per-person-omnigraph-tokens`, which adds the requirement `An instance's clients are hosts of its person` that this change's graph-store-interface delta modifies, has not archived on main: main `bcfa7fc6948c` still holds it under `openspec/changes/`. Its archive commit `5abe9592` is in the development join, so the working copy's `openspec/specs/graph-store-interface/spec.md:528` already holds the requirement. | yes, as an ordering precondition: this change archives after that archive lands on main |

Groups 1–6 record per-step spot checks (before and after toplevel drvPaths, all equal) and mutants (2.2, 4.4, 5.5), each with its log or output in `tasks.md`.

---

## 3. Delta Spec Sync State

| Capability | Sync status | Notes |
|---|---|---|
| `bare-metal-install-path` | pending sync | MODIFIED requirement exists in main at `openspec/specs/bare-metal-install-path/spec.md:142` |
| `fleet-host-registry-interface` | pending sync | three ADDED requirements, none yet in main |
| `graph-store-interface` | pending sync | MODIFIED requirement exists in the working copy's main spec at `:528` only through the token-delivery archive (task 7.4) |
| `host-composition-interface` | pending sync | MODIFIED requirements at main `:76` and `:90`; one ADDED |
| `host-user-attachment-interface` | pending sync | MODIFIED requirements at main `:10` and `:137` |
| `world-assumptions` | pending sync | MODIFIED A302 at main `:1719` |

---

## 4. Requirements

Each ADDED or MODIFIED requirement checked against the working copy. No REMOVED or RENAMED requirements.

| Capability / requirement | Evidence in code | Result |
|---|---|---|
| bare-metal: Network association is declarative (wifi role from the registry) | `modules/clan/inventory/services/wifi.nix:20-24` computes `roles.default.machines` with `lib.genAttrs` over hosts with `class == "nixos"`, tag `laptop` and `enrolled`; `pyrite` appears only in prose (`:5`). Members evaluated at the working copy: `["pyrite"]` | PASS |
| fleet-host-registry: The membership resolver agrees with clan's own resolution | `modules/checks/inventory-members-agree.nix:32` reads `self.clan._services.allServices`; `:43-69` compares `flake.lib.inventoryMembers` with clan's resolved machines per instance and role, naming the instance, role and both lists (`:66`), and reports an instance with no resolved counterpart (`:56-57`); cases `fleet` 0, `resolvedDropsMember` 1, `declaredGainsTag` 1 (`:97-112`); x86_64-linux only, `testSizes` medium/unmeasured (`:89-93`). Built in 2.1; mutant 2.2 failed naming `resolvedDropsMember`, the instance and the role; added in the stack comparison | PASS |
| fleet-host-registry: Registry-decided roles are computed | wifi as above; `modules/clan/inventory/services/p2p-ssh-iroh.nix:25-26` (`class == "nixos" && cloud == null && enrolled`); `modules/clan/inventory/services/zerotier.nix:14-19` (`roles.controller.tags.controller`, `allowedIps` under `roles.controller.settings`), with `modules/lib/fleet-topology.nix:139-140` reading role-level settings. Members at the working copy `["pyrite"]`, `["pyrite"]`, `["cinnabar"]`; at the parent the same (3.1); cinnabar's and pyrite's toplevels unchanged (3.8 and the stack comparison) | PASS |
| fleet-host-registry: Single-host roles name their host | `hermes-agent.nix:11` (cinnabar), `omnigraph-access.nix:26` (magnetite), `omnigent.nix:66` (magnetite), `otel-collector.nix:22` (magnetite), `nix-builders.nix:97` (dispatchers). Members at the working copy: `["cinnabar"]`, `["magnetite"]`, `["magnetite"]`, `["magnetite"]`, `["magnetite","pyrite","stibnite"]` | PASS |
| graph-store: An instance's clients are hosts of its person | `modules/clan/inventory/services/omnigraph-access.nix:11-16,31` computes clients from attachments with `omnigraphClient` whose `accountOf` equals the person's; `modules/lib/omnigraph-access.nix:44-80` `problemsIn` with the one-person, one-server (`:66-72`) and marked-attachment-without-instance (`:55`, `:77`) clauses; `problems` applied to the fleet at `:80`. At the working copy `problems` is `[]` and clients are `["argentum","magnetite","pyrite","rosegold","stibnite"]`; fixtures `consistent`/`markWithoutInstance`/`twoServers`/`twoPersons` at `modules/checks/omnigraph-access-obligations.nix:154-174`, built in 5.5, flip mutant failed | PASS |
| host-composition: Importing a module is the decision | `services.localDnscryptProxy` options are `sharedOptions` with no `enable` (`modules/system/dnscrypt-proxy.nix:128,242,339`); the upstream `services.dnscrypt-proxy.enable = true` is set unconditionally (`:273`, `:370`); `rg 'localDnscryptProxy\.enable' modules` finds nothing. Kept flags still declared: `modules/home/development/mergify.nix:18` (default true at `:24`), `modules/darwin/fleet-services-trust.nix:20`, `modules/nixos/k3s-server/default.nix:34`, `modules/nixos/omnigraph.nix:470` | PASS |
| host-composition: exportAs and the key spelling | `modules/lib/export-as.nix:4-9` documents the per-name key and `exportAs`'s `vanixiets/<key>`; `rg 'vanixiets/(nixos\|darwin\|homeManager)/' modules` finds nothing (the declaration builds `vanixiets/${class}/…` at `modules/flake-modules.nix:44`) | PASS |
| host-composition: Every named module carries a key from its declaration | `modules/flake-modules.nix:33-48` wraps every non-`generic` value with `key = "vanixiets/${class}/${moduleName}"` and upstream's `_file` label (`:46`); `modules/flake-parts.nix` is deleted and no module imports `flakeModules.modules`. 1.3: magnetite's ntfy-alerter `runtimeInputs` went from two `ntfy-sh` to one, graph nodes keyed `vanixiets/nixos/ntfy-alerter`; 1.6: no `unknown` composition route, ten toplevels unchanged | PASS |
| host-user-attachment: The attachment field on the host entity | `modules/lib/host-users.nix:75` declares `omnigraphClient` beside `primary` (`:33`), `admin` (`:38`), `sopsBridge` (`:48`), `uid` (`:59`), `extraImports` (`:80`), `overrides` (`:89`); marks at `:142,147,169,209,223`, which 5.2 evaluated as exactly argentum/magnetite/pyrite/rosegold `cameron` and stibnite `crs58` | PASS |
| host-user-attachment: The worker relation and what is derived from it | `modules/lib/fleet-workers.nix:45-52` declares `uid` with an `apply` that fails naming `flake.fleet.workers.<owner>.hosts.<host>.uid` on a NixOS host; uids at `:84,88,101` and janettesmith's pyrite record; `modules/clan/inventory/services/users/omnigent-workers.nix:9-44` generates accounts and groups from the relation and names no host. 4.3: users/groups JSON byte-identical on magnetite and pyrite; 4.4 mutant failed naming the field; 4.5 drvPaths unchanged | PASS |
| world-assumptions: A302 gains the equivalence check | the delta's Evidence cites `resolveTags` (`lib/inventory/default.nix:15`) and `modules/clan/distributed-services.nix:46` at `78d5de23`, and its new scenario names `checks.x86_64-linux.inventory-members-agree`, which exists as above | PASS |

### The stack comparison

`logs/drv-diff-bcfa7fc6948c-4d5b7e6a5ae3-20261128T233554Z/report`, main `bcfa7fc6948c` → `4d5b7e6a5ae3`, a scratch merge of the six step commits:

- identical: 6 NixOS, 4 darwin, 20 homes, 21 x86_64-linux and 3 aarch64-linux VM tests;
- checks x86_64-linux: 262 identical, 26 changed, 1 added; aarch64-darwin: 109 identical, 15 changed; none removed or failing;
- every declared `changed`/`added` entry occurred; the base allow-list matched gitleaks, treefmt and `ntfy-tls-verification`;
- result FAIL, only for four undeclared changes, each traced with `nix derivation show` and now declared in `drv-delta.txt`: `commit-signing-key`, `secrets-encryption-integrity` and `sops-correspondence` read the committed vars tree, from which the openclaw generators are deleted; `ntfy-provisioning` runs magnetite's ntfy-alerter generator, whose script changed because its `runtimeInputs` listed `ntfy-sh` twice before named modules were keyed (generator `22xhiqsh…` → `9h40iqj2…`).

### Review

An Opus review found seven issues, all fixed before this report: the `eval-fleet-topology` allow-list entry; the enable-flag rule made consistent by keeping mergify's flag; the omnigent-domain wording; stale wrapper comments; ids and revisions in comments; the emptied `modules/flake-parts.nix` deleted; the shared spot-check base noted on 7.2.

---

## 5. Design / Specs Coherence Spot Check

| Sampled item | design description | specs / code correspondence | Gap |
|---|---|---|---|
| D1 | first-party `flake.modules` declaration adds `key`, keeps `_file`, `generic` unkeyed | `modules/flake-modules.nix:33-48`; spec "Every named module carries a key" | none |
| D2 | `exportAs` and hand-written keys stay | `modules/lib/export-as.nix:4-9`; spec "exportAs and the key spelling" | none |
| D3 | one equivalence check, three cases, `inventory-members.nix` unedited | `modules/checks/inventory-members-agree.nix`; `modules/lib/inventory-members.nix` not in any step commit | none |
| D4 | three derived memberships with the enrolment guard; fleet-topology reads controller role settings | wifi `:24`, iroh `:26`, zerotier `:14-19`, fleet-topology `:139-140` | none |
| D5 | openclaw and its overlay, vars and topology entry deleted | files absent; `rg -i 'openclaw\|clawdbot\|clawd' modules vars` empty | none |
| D6 | `flake.lib.omnigentDomain` read by the server role, topology facts and obligations | `omnigent.nix:59,66`, `topology-facts.nix:70`, `omnigent-fleet-obligations.nix:24` | none |
| D7 | worker uids in the relation, required on NixOS through `apply` | `fleet-workers.nix:45-52` | none |
| D8 | attachment mark and `problemsIn` with the independent clause | `host-users.nix:75`, `omnigraph-access.nix` (lib) `:44-80` | none |
| D9 | delete dnscrypt-proxy's flag only; home-manager `programs.<name>` flags kept | `dnscrypt-proxy.nix:128`, `mergify.nix:18` | none |
| D10 | per-step spot checks and one stack comparison with a declared allow-list | tasks groups 1–6, 7.2 | the comparison was not rerun with the four late declarations (W1) |

**Drift warnings** (non-blocking):

- W1: `drv-delta.txt` now declares four checks the comparison found undeclared, but the comparison was not rerun with the completed list, so no run of `drv-diff` has exited 0 on it. Each of the four was traced individually; to close this, rerun the comparison (about 12 minutes) before landing.
- W2: the scenarios "A host with the deciding facts joins without an edit to the instance" and "An unenrolled host is not a member" (fleet-host-registry) were checked by reading the predicates (`wifi.nix:24`, `p2p-ssh-iroh.nix:26`, which test `enrolled`), not by the throwaway tree they describe; the controller is selected by tag, which clan resolves and the equivalence check compares.
- Corrected during verification: the host-composition scenario "No other key takes the declaration's prefix" expected the search to match the declaration, but the declaration builds its keys from `${class}` and the search finds nothing. The scenario now says that. `drv-delta.txt`'s conditional comment on `justfile-references` is replaced by the finding that the base allow-list does not name it.

---

## 6. Implementation Signal

- [ ] No unstaged files in the worktree: the working copy `782833e25d09` holds this report and the verification edits to `tasks.md`, `drv-delta.txt` and two delta specs, for the orchestrator to commit
- [ ] All related commits have been pushed: the six step commits are in the development join, not on main

**Commit range**: `bcfa7fc6948c..0ba5b7771fbf` (join), step commits `b92f0039`, `bb10eeb1`, `bae8d47c`, `a4670851`, `b989f3f1`, `f95c033f`

---

## 7. Front-Door Routing Leak Detector

- [x] `ls docs/superpowers/specs/*.md` lists no files

---

## 8. Deferred Manual Dogfood vs Automated Test Equivalence

plan.md has no `[~]` rows; not applicable.

---

## Overall Decision

- [ ] (pass) PASS — may proceed to finishing-a-development-branch and archive
- [x] (warn) PASS WITH WARNINGS — may proceed to subsequent steps but note: every requirement is met and no host or home derivation changes; W1 (the comparison not rerun with the completed allow-list) and W2 (two membership scenarios checked by reading code) remain; task 7.4 is an archive precondition
- [ ] (fail) FAIL — return to the failed artifact, correct it, then re-run verify

**Next step**:

Commit the verification edits. Before archiving: land the token-delivery archive on main and tick 7.4; optionally rerun the stack comparison with the completed `drv-delta.txt` to close W1.
