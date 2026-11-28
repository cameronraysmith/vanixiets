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

## Capabilities

### New Capabilities
- `secret-rotation` (stratum: `behavioral`): every secret has a rotation interval or the events that make it due; the operator can see what is due, grouped by the place it is rotated; a value a removed reader still holds counts as due; a secret's last rotation is never entered by hand.
- `secret-rotation-interface` (stratum: `interface`): the registry options, the two completeness checks with their mutants, the derivation rule for a value's last change, and the report app's input and output.
  Trust boundary:
  - What this machine guarantees: it guarantees that every encrypted file, legacy value, clan secret and host generator has an entry; that the derivation reads only public data; and that the report states due-ness against the clock of the machine it runs on.
  - What it does not guarantee:
    - that a value whose ciphertext changed was actually replaced. A re-encryption of the same value reads as a rotation.
    - that the issuer revoked the old value.
    - that a copy of the value outside the repository was replaced.
    - that the operator runs the report.

### Modified Capabilities
- `world-assumptions` (stratum: `world`): adds A393 (a pushed commit stays readable to anyone indefinitely) and A394 (a reader key decrypts every value ever encrypted to it), and adds the rotation terms to the designation table.

## Impact

- Code:
  - new `modules/lib/secret-rotation.nix` (options, places, classes, derivation of hosts);
  - entries beside every secret's definition in `modules/**` (about 60 files that declare a seam entry, a `sops.secrets` value or a clan-core service instance, plus `modules/lib/secret-rotation/operator.nix` for the operator files and the secrets outside the tree);
  - new `modules/checks/secret-rotation-registry.nix`;
  - a fleet obligation registered in `modules/checks/machines.nix`;
  - new `modules/apps/secret-rotation-report.{nix,py}`.
- Hosts: none. Nothing deployed changes.
- Steps the operator does by hand: answer the questions in `design.md`, then work through the batches the report prints. Rotating is outside this change.
