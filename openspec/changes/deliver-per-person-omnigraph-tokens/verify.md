# Verification Report

> This file is produced by the `openspec-verify-change` skill after apply completes, to confirm that the
> implementation is consistent with the specs / design / tasks. Any failed check must be returned to its
> corresponding artifact for correction before re-running verify.

**Change**: `deliver-per-person-omnigraph-tokens` (CAM-146)
**Verified at**: `2026-11-28 20:30` UTC, against `mtxmutnn` (`e1214286`, the change's text), `pwqqqxqw` (`446b9532`, code, policy, checks, docs, topology), `ourwnylw` (`68f305a7`, the generated vars) and `usnrknpo` (`d09ca139`, the Linear binding), on `uwqnlpuo` (`38fc76ea`)
**Verifier**: `openspec-verify-change` (omp)

**Verdict**: PASS WITH WARNINGS.
The token reaches exactly the five client hosts and the person, each copy readable by the person's account alone; the server adds the actor `cameron` exactly as it adds `monitor`; the policy grants the `people` group what the design states and nothing more, and its check fails when that grant is widened; the homes read the file where it is delivered and the secure store elsewhere; the obligation and the inventory assertion catch the mismatches they claim to. One warning: the code commit edits a main spec's requirement directly instead of carrying the change in the delta.

## Scope

The four commits' diffs; the change's proposal, design, tasks and two delta specs; `modules/nixos/omnigraph.nix` and `modules/nixos/omnigraph-server.nix` for the credentials and the cluster-apply unit; the builder's report (the last result of `history://OmnigraphAccess`), read as claims.

## Method

Evaluations and builds ran on magnetite from the commits copied there with `nix flake archive` (scratch clone `/tmp/cam146/repo`), builds through `nix-build-locked`; nothing was decrypted.

- One expression over every `nixosConfigurations` and `darwinConfigurations` host at `d09ca139` and at `38fc76ea`: the entry `crs58-omnigraph-token` and its resolved file, the clan generator's presence, every home's `magnetite` target source, the attachments, the obligation's failures; magnetite's `extraBearerTokenFiles`, `omnigraph-server`'s unit, and the admin generator `omnigraph-bearer-tokens`; the old `settingLayers` reader against `flake.lib.inventorySettingValues` over every declared setting (`logs/cam146-verify-eval-{tip,base}-20261128-151130.json`, expression `logs/cam146-verify-eval.nix`; earlier attempts failed on the standalone homes' impure read of `/home/crs58/.config` and on my own syntax, and their empty outputs are void).
- The obligation over configurations extended with one forced value each, the standalone homes' target, and a mutant commit adding `pixel7` to the client role (`logs/cam146-verify-mutants-20261128-*.log`, expression `logs/cam146-verify-mutants.nix`).
- `checks.x86_64-linux.omnigraph-cluster-actor-policy` built at `d09ca139` and at a mutant commit adding `branch_delete` to the `people-data` rule (`logs/cam146-verify-policy-*.log`); `checks.x86_64-linux.fleet-topology-fresh` built at `d09ca139` (`logs/cam146-verify-topology-*.log`); the two built `omnigraph-server-bearer-tokens` helpers diffed.
- On stibnite: the sops metadata of `vars/shared/crs58-omnigraph-token/token/secret`, its recipients only, matched against the public keys in `sops/machines/*/key.json` and `sops/users/*/key.json`, and the `machines/` and `users/` links.

## 1. Structural validation

`openspec validate deliver-per-person-omnigraph-tokens --strict`: valid.

## 2. Task completion

1.1 to 5.3 are `- [x]`; 6.1 to 6.3 follow the deploys.

## 3. Security

- **Recipients.** The secret's six age recipients are the machine keys of argentum, magnetite, pyrite, rosegold and stibnite and the user key of `cameron`, which is also `crs58`'s; its links name the same five machines and `users/cameron`. No other host, and no other person, can decrypt it.
- **Deployed copies.** At `d09ca139` the entry exists on exactly those five hosts, each at `/run/secrets/vars/shared/crs58-omnigraph-token/token`, `share = true`, mode `0400`, `neededFor = "services"`, no `restartUnits`, owner `crs58` on stibnite and `cameron` on argentum, magnetite, pyrite and rosegold, group `root` on NixOS and `wheel` on darwin, which mode `0400` gives nothing. The other accounts on those hosts (`omnigent-cameron` and `omnigent-janettesmith` on magnetite and pyrite, `christophersmith` on argentum, `janettesmith` on rosegold) cannot read it. cinnabar, electrum, galena, scheelite and blackphos have neither the entry nor the clan generator.
- **Admin's token.** The generator `omnigraph-bearer-tokens` on magnetite evaluates the same at both commits (share, files, final script), and `ourwnylw` adds only `vars/shared/crs58-omnigraph-token/`.
- **The server.** Against `38fc76ea`, `omnigraph-server`'s unit differs in two places only: `LoadCredential` gains `bearer-token-cameron:/run/secrets/vars/shared/crs58-omnigraph-token/token`, beside `monitor`'s, and its `omnigraph-server-bearer-tokens` start helper reads one more credential, `--rawfile cameron … bearer-token-cameron` with `actors ["cameron","monitor","seeder"]`, so the actor the server assigns is `cameron`. Being a credential, the file is read by the service manager, whatever its owner.
- **The rights.** `server.policy.yaml` gives `people: [cameron]` `graph_list` alone at the cluster scope; `examples.policy.yaml` gives the group `read`, `invoke_query`, `change`, `branch_create` and `branch_merge`, on any branch, and nothing that applies a schema (and so deletes a graph by cluster apply), deletes a branch, exports, maintains, reclaims or manages configuration. The policy check builds at `d09ca139`; with `branch_delete` added to `people-data` it fails: `cameron-no-branch-delete: expected Deny but got allow`.

## 4. Requirements

| Requirement | Evidence | Result |
|---|---|---|
| A person's token is one shared entry on the members of their omnigraph-access instance | §3: the entry on the five members, `share`, `0400`, no `restartUnits`, `openssl rand -hex 32` (`modules/clan/services/omnigraph-access/flake-module.nix`, `tokenEntry`); none on cinnabar | PASS |
| The token's owner and reader follow the roles | owners as in §3; magnetite's `extraBearerTokenFiles` maps `cameron` to the entry's path and `monitor` to `omnigraph-monitor-token/token` | PASS |
| A person's home reads the delivered token | the `magnetite` target's source is `file: /run/secrets/vars/shared/crs58-omnigraph-token/token` for cameron's home on argentum, magnetite, pyrite and rosegold and crs58's on stibnite; `store: {}` for cameron's home on cinnabar, electrum, galena and scheelite, crs58's on blackphos, and the standalone `crs58@aarch64-darwin` and `cameron@x86_64-linux` homes; at `38fc76ea` every one was `store` | PASS |
| A host's delivery mismatch fails its machine check | over pyrite with the owner forced to `root`, pyrite with the target forced to `store`, magnetite with the actor's file forced elsewhere, and magnetite with it forced to the monitor's token, the obligation returns one message naming the host and the mismatch; over the unmodified hosts it returns none, on all ten | PASS |
| An instance's clients are hosts of its person | `problems` is `[]` at `d09ca139`; with `pixel7`, a fleet host without the person, added to the client role, evaluating `problems` and `checks.x86_64-linux.nixos-cinnabar.drvPath` both fail with `client pixel7 carries no attachment of cameron` | PASS |
| The registry holds exactly the fleet's sixteen judges; three judges are bound to one class | the literal list in `modules/checks/machines.nix` is the delta's sixteen keys in the same order, and `checks.x86_64-linux.nixos-cinnabar` at `d09ca139`, which asserts that list equal to the registry, evaluates to its derivation; `resolverReloadObligations` and `sopsBootInstallObligations` declare `classes = [ "darwin" ]` and `hetznerBootLoader` `[ "nixos" ]`, and `omnigraphAccess` declares none, taking the default of both (read) | PASS |

## 5. Coherence

- The settings reader moved to `modules/lib/inventory-members.nix`: over all 76 declared role and machine settings of the inventory and every setting name they use, the old `settingLayers` reader and `flake.lib.inventorySettingValues` give the same values; `checks.x86_64-linux.fleet-topology-fresh` builds at `d09ca139`, so the regenerated `packages/docs/diagrams/topology/` files match the commit's evaluation.
- The after-deploy steps: `services.omnigraph`'s own description says a direct apply requires the server stopped and that converging is "stop `omnigraph-server`, `systemctl restart omnigraph-cluster-apply.service`, then start `omnigraph-server`", `restart` because the unit stays `active (exited)`; tasks 6.2 and the design's migration plan say the same.
- W25: `pwqqqxqw` rewrites the requirement "The monitor actor reads and nothing else" in `openspec/specs/graph-store-interface/spec.md` directly, and its row in the satisfaction table, while the change's delta for that capability only adds requirements. The edit is true to the code, but the change's own record does not carry it, and archiving the change will not show it as modified. Remedy: move the edit into the delta as a MODIFIED block and restore the main spec until archive.

## 6. What remains for deployed hosts

Tasks 6.1 to 6.3: deploy magnetite and confirm the server restarted with the actor; stop the server, restart `omnigraph-cluster-apply.service` and start the server; deploy the four other clients, remove the hand-stored credential on stibnite, and check `omnigraph access --target magnetite` names `cameron` on stibnite and pyrite.
