## 1. Registry options

- [ ] 1.1 Add `modules/lib/secret-rotation.nix`.
  - It declares `flake.secretRotation.{places,classes,secrets,destroyedReaders}` as typed flake-parts options, per the registry requirement of `secret-rotation-interface`. Use enums built from the declared place and class names. `procedure`, `store` and `origin` are fixed enums.
  - It derives `resolved.{hosts,readers}` from `builtins.readDir` of the flake source.
  - Verify by evaluation: `nix eval .#lib.secretRotation.secrets --apply builtins.length` evaluates. A scratch entry with `place = "cloudfare"`, evaluated from a throwaway commit, fails and names the allowed places.
- [ ] 1.2 Declare `places`: `clan`, `cloudflare`, the GitHub accounts, `linear`, `langfuse`, `hetzner`, `gcp`, `aws`, `cachix`, `healthchecks`, the single-service consoles, `keystore`, `offline`, `terraform`, `host-local` and `k3d`. Each gets the URL and account from the inventory's Consoles section. Verify by evaluation: `nix eval --json .#lib.secretRotation.places --apply builtins.attrNames`.
- [ ] 1.3 Declare `classes` with D5's intervals, triggers and source ids (R1–R44, C2SP), with D13's dated event on 2030-01-01 for `recipient-key` and class `identifier` (D12) with no interval and no triggers. Verify by evaluation: `nix eval --json .#lib.secretRotation.classes` matches D5's table row for row.
- [ ] 1.4 Set `destroyedReaders` to the one key D8 records: the age recipient the retired `&dev` anchor named in `.sops.yaml` before its removal, read from that revision. Verify by evaluation: `nix eval --json .#lib.secretRotation.destroyedReaders` is that one-element list.

## 2. Entries beside definitions

- [ ] 2.1 Add a `flake.secretRotation.secrets."vars:<generator>"` entry in each file that declares a `vanixiets.secrets.<generator>`. Take kind, place, class and overlap from the inventory log. Verify by evaluation: the fleet obligation of 3.1 reports no problem on every checked host.
- [ ] 2.2 Add entries for the clan-core service generators in the inventory files that instance them: `openssh`, `openssh-ca`, `openssh-cert`, `tor_tor`, `emergency-access`, `state-version`, `zerotier-*`, `user-password-*`, `wifi.fleet`, `p2p-ssh-iroh-iroh`. Verify by evaluation: as 2.1.
- [ ] 2.3 Add `sops:<name>` entries for `sops/secrets/*`. The machine age keys go in `modules/lib/fleet-deployer.nix` or beside `flake.lib.darwinMachineKeys`; the OpenTofu credentials go in `modules/terranix/*`; the Langfuse viewer keys go in `modules/apps/langfuse-query.nix`. Verify by evaluation: 3.2 reports no problem for `sops/secrets`.
- [ ] 2.4 Add `legacy:<file>#<key>` entries beside each home's `sops.secrets` declarations, the other people's tokens under their own GitHub and Linear places (D11). `secrets/shared.yaml`, the bridge and cluster files, and the `outside:` entries (the three Actions secrets, the reader keys, the pinned host keys, the OpenTofu deploy keys, the ZeroTier metrics token) go in `modules/lib/secret-rotation/operator.nix`. Declare the `mirrors` of D14. Verify by evaluation: 3.2 reports no problem for `secrets/`.
- [ ] 2.5 Mark `retired = true` any of the 15 retired items the cleanup change of D10 has not yet deleted when this lands. Verify by evaluation: 3.2 reports no problem for them, and the report lists them under "delete".

## 3. Completeness checks

- [ ] 3.1 Register the fleet obligation `secret-rotation-entries` beside its judge and add its key to `registeredObligations` in `modules/checks/machines.nix`. Its judge is one `flake.lib.mkJudgeCheck` with an accepting fixture and a one-problem mutant. Verify by building: `nix build .#checks.x86_64-linux.secret-rotation-entries-judge` passes. Building with the mutant's expected count set to 0 fails.
- [ ] 3.2 Add `modules/checks/secret-rotation-registry.nix` with the phantom-directory and dangling-entry mutants, plus a `testSizes.checks` entry. Verify by building: `nix build .#checks.x86_64-linux.secret-rotation-registry` passes. Deleting one entry in a throwaway commit makes it fail and name the item.

## 4. Report app

- [ ] 4.1 Add `modules/apps/secret-rotation-report.{nix,py}`.
  - The derivation embeds the registry JSON. At run time the script reads git and sops metadata in the working tree and calls `gh secret list` when available.
  - It implements D4: the public-half rule, the earliest-revision `lastmodified` rule with the data-key-renewal skip, and removed readers.
  - It implements D7: batches, host sets, mirrors, ordering and the per-procedure step templates.
  - Options: `--as-of`, `--place`, `--json`.
  - Verify by running: `nix run .#secret-rotation-report -- --as-of 2026-11-28 --json` at trunk `0d7a12c3f3c0`, with the registry populated, gives these results:
    - `legacy:secrets/shared.yaml#GITHUB_TOKEN` dated 2025-09-10;
    - `vars:emergency-access@cinnabar` dated 2025-11-13;
    - `legacy:secrets/shared.yaml#FAST_FORWARD_PAT` due, naming `&blackphos` and the three family members' keys among its removed readers, and not `&dev`;
    - ten live values due on account of removed readers, and none due on account of `&dev` alone.
- [ ] 4.2 Add the app to `modules/checks/apps.nix` where apps are listed. Verify by building: the apps check builds `secret-rotation-report`.
- [ ] 4.3 Add a unit test beside the script that runs the derivation on a scratch repository built with a throwaway age key in the test's temporary directory. It covers `updatekeys` (no new date), `rotate` across a multi-value file (no new date), a new value (new date), a key deleted from a multi-key file (others unchanged), and a rename (date kept). Verify by building: the test derivation passes. Each case fails when its rule is removed.

## 5. Documentation

- [ ] 5.1 Add a "Rotation" section to `packages/docs/src/content/docs/guides/secrets-management.md`. It covers how to read the report, the batch order, and the response to a reader's compromise: rotate the reader key, `sops rotate`, then rotate every value the report lists for that reader. Verify by reading the delivered page after the docs build.

## 6. Integration Verification

- [ ] 6.1 With 1–5 landed, verify by running the report at trunk: its overdue list matches the inventory log's list of 2026-11-28 (18 overdue at the D5 intervals) for the same `--as-of`, and every place in the output is a declared `places` name.
