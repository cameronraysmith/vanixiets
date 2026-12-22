---
linear_story_id: CAM-147
linear_story_identifier: CAM-147
linear_story_title: "Track when each secret was last rotated and batch due rotations by where they are done"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-147/track-when-each-secret-was-last-rotated-and-batch-due-rotations-by
linear_story_state: Todo
linear_team: CAM
last_synced_state: Todo
last_synced_at: "2026-11-28T20:11:59Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-28T20:11:59Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-147 in Todo (team CAM, no project) on proposal.md; no CAM story covered rotation tracking (CAM-87, CAM-107, CAM-129 are adjacent and closed or unrelated); description seeded from proposal.md; awaiting the operator's answers to Q1-Q12" }
---

## Why

The repository is public and holds about two hundred live secret values, encrypted with sops. Anyone keeps every ciphertext ever pushed, and a later compromise of any key that was a reader decrypts it, so only replacing a value at its issuer protects it. Nothing records when a value last changed or when it is next due, and nothing groups the work by where the operator has to go to do it. On 2026-11-28, against the intervals proposed here, 18 values are overdue (the oldest is a GitHub token 353 days past due), and 49 are still readable through history by a key that is no longer their reader.

Every reader key today is classical X25519, so a quantum computer able to recover a private key from its public half, which the repository publishes, would open every value ever committed. The sops locked here already reads and writes age's post-quantum hybrid keys, and the locked nixpkgs' age 1.4.0 generates them by default, inside the fleet's clan too, which carries that age in place of the older one clan-core bundles; only ssh-to-age cannot produce them. Re-encrypting protects only values written afterwards, so the move to post-quantum readers also means replacing every value committed so far, which is the work this registry organizes.

## What Changes

Decisions tagged `D<n>` are developed in `design.md`; the inventory behind the counts is `logs/secret-inventory-20261128-150209.md` (ignored by git, regenerable).

- **A rotation registry (D1, D2).**
  - `flake.secretRotation` declares every managed secret: its store and location, whether the fleet generates it or an issuer does, the place the operator rotates it, the procedure, the interval class, whether the issuer allows two live values at once, and the copies that rotate with it.
  - Each entry is written in the file that defines the secret.
  - Places, classes and their intervals, and the sources behind each interval, are declared once.
  - Hosts are derived from the tree rather than declared.
- **Completeness without a clock (D3).** Two checks:
  - A fleet obligation fails a host whose generators lack an entry.
  - A structural check fails when an encrypted file, a value in a legacy file, or a clan secret lacks an entry, or when an entry names nothing in the tree. Each check has mutants.
- **Last rotation derived, not entered (D4).**
  - The date a value last changed is the sops `lastmodified` of the earliest revision carrying its current ciphertext. A data-key renewal is not counted. Where a key's public half is committed, the public half's last change is used instead.
  - Readers that were removed while the value stayed live are reported.
  - No date is hand-entered for anything in the encrypted tree.
- **Intervals sourced, adjusted for a public repository (D5).**
  - 90 days for cloud and forge tokens.
  - 365 days for third-party keys, App keys, service tokens and webhook secrets.
  - 730 days for signing keys, host identities and reader keys.
  - 1095 days for CA keys.
  - Memorized passwords and data-at-rest keys rotate on events only.
  - A removed reader holding a live value makes that value due now, unless its key is recorded as destroyed, as the retired development key is (D8).
- **One report, batched by place (D6, D7).** `nix run .#secret-rotation-report`, run from the checkout, prints the due and overdue secrets:
  - one batch per place: one console account, or one clan regenerate-and-deploy per host set;
  - ordered inside a batch so consumers move before the old value is revoked;
  - each batch carries its runbook, generated from the registry.
- **Issuer expiry and retired material (D9, D10).** GitHub and Cloudflare tokens get an expiry at the issuer of their interval plus 30 days. The 15 retired vars and secrets are deleted by a separate cleanup change, which also removes the retired remote-build key's authorizations; the retired Cachix token is revoked at Cachix.
- **No scheduled effect** until a due batch is found forgotten (D6).
- **Reader keys typed and placed (D16).** `flake.secretRotation.readerKeys` records each reader key's type (classical X25519, SSH-derived X25519, post-quantum hybrid, hardware-tagged hybrid), its custody (file, password manager, hardware, offline) and its roles (root, home, machine, deployer, CI, recovery). The registry check ties every reader in the tree to an entry, keeps new key material post-quantum from its first commit, and requires a post-quantum recovery key to read both trees, which today's offline key does not. The report lists what one stolen key file opens, through the machine and bridge keys it unlocks.
- **The post-quantum move as the first dated batch (D13, D17, D18, D19).**
  - `datedBatches.post-quantum-readers` has a date (fixed at 180 days after the report first runs), retires the classical reader types, lists its re-encryption commits, and has an enforcement switch turned on when the classical keys are retired.
  - `--batch post-quantum-readers` reports each value as still classical, re-encrypted but not replaced, replaced, accepted, not secret, or without repository ciphertext, ordered by a risk class (`outside`, `trust`, `inside`, `data`, `accepted`, `none`).
  - Only a declared re-encryption commit that leaves no classical reader and renews the data key is exempt from counting as a rotation and from the removed-reader rule; the report warns when a re-encryption was split across two commits.
  - The batch's steps: a trial of the root's custody at one YubiKey; new identities, with the old root's jobs split between a root held on YubiKeys and new home keys; a new correspondence rule in place of ssh-to-age; new readers added inside out along the key chain (root, machine keys, bridge keys, vars), with new key material post-quantum from its first commit; one re-encryption commit per store (`updatekeys` then `rotate`, the intermediate state never pushed); replacement of values by risk class; retirement of the classical keys, the offline recovery key included.
  - The earlier plan, a dated event on 2030-01-01 for every reader key, is dropped.
- **Decided by the person (D20)**: values are replaced in the risk-class order with none accepted as disclosed yet; people get independent post-quantum keys, not derived from SSH keys; keys are generated outside clan and imported; ciphertext stays public for now; enforcement is both the registry check, turned on when the classical keys are retired, and `AGE_PQC_REQUIRED` in shells once age 1.4 is available; the recovery key is a post-quantum key kept in the person's Bitwarden vault, so the vault alone opens every secret in both trees with no touch and no hardware, permanently for what is committed and after the classical keys are retired; rest before transit; and the batch's date is 180 days after the report first runs, with new keys and re-encryption in the first 90.
- **Decided by the person (D21)**: the key that opens the whole tree is split into a root used only by the person for re-keying and editing and new file-based post-quantum home keys; the root is one `age1tagpq1` reader per YubiKey through age-plugin-yubikey, with the vault-held recovery key as its backup in both trees, subject to a trial at one key, and agent sessions and jobs without a terminal can no longer decrypt as the root, though one that can read the unlocked vault decrypts everything through the recovery key; the batch stays in this change, so later tasks give every host a new machine key and rewrite every secret file's readers; today's offline admin key is destroyed and the CI key rotated at the batch's last step, after their replacements have each decrypted a file in every tree; and a value treated as disclosed is marked `accepted`, apart from "not secret".
- **Open questions for the person** (design.md, "Open questions for the person"): whether the file-based post-quantum keys, and machine keys stored to the recovery key alone, may be made before the root exists, against D18's root-first order; and how long the key's PIN stays cached, which the trial did not isolate. Which tagged stanza clan writes is settled: the fleet's clan carries the fleet's age and writes the newer one. The trial's sops half ran on 2026-12-06; its clan half remains, and the root's custody reopens only if the trial does not confirm it.
  - The first of these is resolved, 2026-12-22: the two root keys are readers of every stored private key, added by `ed92c528d815` on 2026-12-18 (design.md, open question 1).

## Capabilities

### New Capabilities
- `secret-rotation` (stratum: `behavioral`): every secret has a rotation interval or the events that make it due; the operator can see what is due, grouped by the place it is rotated; a value a removed reader still holds counts as due, unless that reader's key was destroyed or it was a classical reader removed by the post-quantum move's declared re-encryption; a secret's last rotation is never entered by hand; every reader key has a recorded kind and custody; the operator can see every value a classical reader key can read and the post-quantum move's progress.
- `secret-rotation-interface` (stratum: `interface`): the registry options, the two completeness checks with their mutants, the derivation rule for a value's last change, and the report app's input and output.
  Trust boundary:
  - What this machine guarantees: it guarantees that every encrypted file, legacy value, clan secret, host generator and reader key has an entry; that a reader key's recorded type agrees with its public key; that the derivation reads only public data; and that the report states due-ness and a dated batch's progress against the clock of the machine it runs on.
  - What it does not guarantee:
    - that a value whose ciphertext changed was actually replaced. A re-encryption of the same value reads as a rotation.
    - that the issuer revoked the old value.
    - that a copy of the value outside the repository was replaced.
    - that the operator runs the report.
    - that a reader key's private half lives only where its recorded custody says.
    - that a post-quantum reader resists a quantum computer; that is age's claim (A590).

### Modified Capabilities
- `world-assumptions` (stratum: `world`): adds A393 (a pushed commit stays readable to anyone indefinitely), A394 (no age recipient type is forward-secret: a reader key decrypts every value ever encrypted to it), A589 (sops wraps a file's data key once per reader, accepts classical and post-quantum readers together, and keeps the data key on `updatekeys`), A590 (a value committed under a classical reader is open to a future quantum computer; one under only hybrid readers is believed not to be), A591 (clan-core's clan-cli and ssh-to-age generate only classical keys, and clan accepts imported post-quantum keys), A592 (a reader key's recorded custody is where its private half lives), A688 (sops reaches a tagged reader through the first `age-plugin-tagpq` on `PATH`, whose age version decides the stanza), A689 (`AGE_PQC_REQUIRED` stops the age command-line tool, not sops, from encrypting to a classical reader), A690 (clan-core's clan-cli runs sops with its bundled age's tagged-reader plugin and its own nixpkgs' plugins, and drops flake-reference plugins) and A691 (age-plugin-yubikey 0.6.0 decrypts both tagged stanza versions on the key, prompts for the touch only by its LED, and fails closed without the key, as observed in the trial), and adds the rotation and post-quantum terms to the designation table. A591 and A690 hold of clan-core's package as clan-core builds it; the fleet's clan carries the fleet's age instead.

## Impact

- Code:
  - new `modules/lib/secret-rotation.nix` (options, places, classes, derivation of hosts);
  - entries beside every secret's definition in `modules/**` (about 60 files that declare a seam entry, a `sops.secrets` value or a clan-core service instance, plus `modules/lib/secret-rotation/operator.nix` for the operator files and the secrets outside the tree);
  - new `modules/checks/secret-rotation-registry.nix`;
  - a fleet obligation registered in `modules/checks/machines.nix`;
  - new `modules/apps/secret-rotation-report.{nix,py}`;
  - for the post-quantum batch: `modules/checks/sops-correspondence.nix`, `pkgs/by-name/vanixiets-secrets` (`provision-bridge-key`) and its check, the dev shells' age (`modules/devshells/`), the secrets guide's workstation key procedure, `.sops.yaml`, `sops/users/*`, `sops/machines/*`, and the readers and data keys of every file under `secrets/`, `sops/secrets/` and `vars/`.
- Hosts: none for the registry, checks and report. The post-quantum batch changes every host's machine key and every secret file's readers, in HOST STEPs.
- Steps the operator does by hand: answer the questions in `design.md`, generate the new identities, run the batch's HOST STEPs and PERSON STEPs, then work through the rotation batches the report prints.
