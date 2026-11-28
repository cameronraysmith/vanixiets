Groups 1 to 3 are one commit, the generated vars of group 4 a second, both after this text's commit; group 6 follows the deploys.
Evaluations and builds run on magnetite from a commit copied there with `nix flake archive`, builds through `nix-build-locked`; no darwin system closure is built, only its `drvPath` evaluated.

## 1. The service and its judge

- [x] 1.1 Add `modules/clan/services/omnigraph-access/flake-module.nix` (roles `server` and `client`, setting `person`, the keyed token entry of D1, the owner of D5) and the instance `modules/clan/inventory/services/omnigraph-access.nix` (person `cameron`, server magnetite, clients argentum, magnetite, pyrite, rosegold, stibnite). — verify: the entry's resolved owner, mode, `neededFor` and `restartUnits` on the five clients and its absence on cinnabar, electrum and galena (evaluation).
- [x] 1.2 Add `modules/lib/omnigraph-access.nix` (`flake.lib.omnigraphTokenGenerator`, `flake.lib.omnigraphAccess`, `fleetObligations.omnigraphAccess`), register the key in `modules/checks/machines.nix` and assert `problems` there; move `settingLayers` into `modules/lib/inventory-members.nix` as `flake.lib.inventorySettingValues` and read it from `modules/lib/fleet-topology.nix` and its test; regenerate `packages/docs/diagrams/topology/` (`just topology-generate`), which now shows the instance. — verify: `problems` is `[]`, `failures` is `[]` on the five clients and on cinnabar, electrum and galena, and each mutant of the spec's scenario returns one message (evaluation); `checks.x86_64-linux.eval-fleet-topology`, `eval-inventory-members` and `fleet-topology-fresh` pass (build).

## 2. The actor and its rights

- [x] 2.1 Set the actor in the service's `server` role (D2); add `people: [cameron]` and its rules to `server.policy.yaml` and `examples.policy.yaml` (D3); add the person's allow and deny cases to `checks.x86_64-linux.omnigraph-cluster-actor-policy`; modify `The monitor actor reads and nothing else` in this change's `graph-store-interface` delta. — verify: magnetite's `extraBearerTokenFiles` (evaluation); the policy check passes (build); `openspec validate deliver-per-person-omnigraph-tokens --strict` passes (command).

## 3. The home and the guide

- [x] 3.1 Read the delivered file in the `magnetite` target of `modules/home/users/crs58/default.nix` (D6), and describe the person's actor in `packages/docs/src/content/docs/development/operations/omnigraph.md`. — verify: the rendered `.omnigraph/config.yaml` of cameron's home on pyrite and of crs58's home on stibnite names `/run/secrets/vars/shared/crs58-omnigraph-token/token`, and the target on cinnabar keeps `store` (build of the two files, evaluation on cinnabar).

## 4. The token

- [x] 4.1 Generate `crs58-omnigraph-token` with `clan vars generate magnetite --generator crs58-omnigraph-token` in a throwaway clone of the group 1 to 3 commit with `CLAN_NO_COMMIT=1`, and stage `vars/shared/crs58-omnigraph-token/` into its own commit. — verify: the token's recipients are the five clients and the person; `vars/per-machine/magnetite/omnigraph-bearer-tokens/` is byte-identical to `trunk()`'s (command).

## 5. Integration Verification

- [x] 5.1 Every client's configuration evaluates with the vars: magnetite's and pyrite's toplevel and the `drvPath` of `darwin-stibnite`, `darwin-argentum`, `darwin-rosegold` and `darwin-blackphos`. — verify: each `drvPath` (evaluation).
- [x] 5.2 The machine checks `nixos-magnetite`, `nixos-pyrite`, `nixos-cinnabar`, `nixos-electrum` and `nixos-galena`, `test-size-classes`, `secrets-seam-confinement`, `shared-vars-obligations` and `home-manager-crs58` pass. — verify: each built on magnetite (build).
- [x] 5.3 `openspec validate deliver-per-person-omnigraph-tokens --strict` passes. — verify: its output (command).

## 6. After the deploys

- [x] 6.1 Deploy magnetite; confirm `omnigraph-server` restarted with the actor, restarting it by hand if the deploy did not. — verify: `systemctl show omnigraph-server -p ActiveEnterTimestamp` after the deploy, and its journal free of a refused token file (command). Done: generation 301 switched at 20:45:28Z and the deploy restarted the server (`ActiveEnterTimestamp` Fri 15:33:44 → Sat 20:45:28), its assembled tokens naming `admin, cameron, monitor, seeder` (`logs/agent-reports-20261128/DeployMagnetiteCam146.md`); the server's journal since 20:44Z holds no refusal or error, only `loaded bearer token source` at each start (`logs/cam146-archive-magnetite-20261128T233654Z.log`).
- [x] 6.2 Apply the policies: stop `omnigraph-server`, `systemctl restart omnigraph-cluster-apply.service`, start `omnigraph-server`. — verify: the apply unit's journal reports a converged apply (command). Done: the apply ran 20:45:51–20:45:54Z with the server stopped, exit 0, `"status": "complete"`, `"converged": true`, revision 1 → 2 (`DeployMagnetiteCam146.md`; the journal line again in `logs/cam146-archive-magnetite-20261128T233654Z.log`); as cameron, `omnigraph access` on magnetite grants `read, change, branch_create, branch_merge, invoke_query` and, on `main`, no `schema_apply` or `branch_delete`.
- [x] 6.3 Deploy stibnite, pyrite, argentum and rosegold; on stibnite, after its activation, run `omnigraph credentials remove --target magnetite`. — verify: `omnigraph access --target magnetite` names the actor `cameron` and its granted actions on stibnite and pyrite, and `omnigraph credentials export --target magnetite | wc -c` is 64 (command). Done:
  - stibnite activated by the person steering; pyrite generation 134 (`logs/agent-reports-20261128/DeployPyriteCam146.md`, where Studio and its Claude Agent work); argentum and rosegold by clan at main `bcfa7fc6` (`logs/clan-update-argentum-20261128-183150.log`, `logs/clan-update-rosegold-20261128-183346.log`), each token file `cameron`'s, 0400, 64 bytes, and `omnigraph access` naming `cameron` on both.
  - On stibnite and pyrite `omnigraph access --target magnetite` gives `actor: cameron` and graph-wide `read, change, branch_create, branch_merge, invoke_query` (`logs/cam146-archive-stibnite-20261128T233646Z.log`, `DeployPyriteCam146.md`).
  - `credentials export | wc -c` is 65, not 64, on both: the CLI ends its output with a newline. Without it the export is byte-identical to the 64-byte token file (same logs); the expectation of 64 was wrong.
  - The `credentials remove` that was run missed the keychain item, because it ran under a temporary configuration with a fresh owner identity; the item and `~/.omnigraph/credentials` were then deleted directly (`logs/agent-reports-20261128/DeployMagnetiteAdminRotation.md`, which also records admin's token rotated at magnetite generation 302).
