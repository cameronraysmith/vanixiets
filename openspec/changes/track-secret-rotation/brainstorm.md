<!--
Raw capture. This change was explored by an agent without an interactive
brainstorming session; the questions that need the operator are collected at
the end and repeated, with recommendations, in design.md's Open Questions.
-->

# Tracking secret rotation: exploration log

## Background

The repository is public (`gh repo view cameronraysmith/vanixiets` reports `PUBLIC`, 2026-11-28) and holds about two hundred live secret values in three sops stores: clan vars (`vars/`), clan secrets (`sops/secrets/`) and the legacy tree (`secrets/`, governed by `.sops.yaml`).
Nothing records when a value was last replaced or when it should next be, and nothing groups the work by where the operator has to go to do it.
An inventory was built on 2026-11-28 from the tree of trunk `0d7a12c3f3c0`, from file names, sops metadata and git history only; no value was decrypted.
It is written to `logs/secret-inventory-20261128-150209.md` (ignored by git).

## Q1. Which signal tells a value change from a re-encryption?

Experiment on scratch files under `/tmp/sopsexp` with two throwaway age keys and sops 3.13.3:

| operation | `sops.lastmodified` | `sops.mac` | value ciphertext | recipient stanzas |
|---|---|---|---|---|
| `sops updatekeys` (add a recipient) | unchanged | unchanged | unchanged | every stanza rewritten |
| `sops updatekeys` (remove a recipient) | unchanged | unchanged | unchanged | rewritten |
| `sops rotate -i` (new data key, same values) | changed | changed | changed | rewritten |
| `sops set` to a new value | changed | changed | changed for that key only | unchanged |
| `sops set` to the same value | changed | changed | unchanged | unchanged |
| `sops edit` changing one key of three | changed | changed | changed for that key only; others byte-identical | unchanged |
| `sops edit` with no change | not written (exit 200) | - | - | - |
| `sops -e` twice on the same plaintext | - | - | differs | - |

So the ciphertext of a value is stable under everything except a new value, a new data key, or a fresh encryption.
`lastmodified` is file-wide: it moves when any key of a multi-key file is set, deleted or re-set to the same value.

clan-core (`git.clan.lol/clan/clan-core` at `78d5de23b`, 2026-11-23): `clan vars generate` and `clan vars set` write each file with a fresh `sops --encrypt` (`clan_lib/vars/secret_modules/sops.py` `_set` → `encrypt_secret`), and recipient changes go through `sops updatekeys` (`clan_cli/secrets/sops.py` `update_keys`, called from `fix`).
clan keeps no rotation metadata; `.validation-hash` (20 generators here) records the inputs a generator was run with, not when.

Applied to the repository's history (218 encrypted files, author dates, `--follow`):

- 186 files: the sops `lastmodified` agrees within two days with the commit that last changed the value ciphertext.
- 30 files: `lastmodified` is older than the first commit, by up to three weeks. They were imported on 2025-11-24 (`ab10e1068`, "wholesale migration from test-clan"); the file kept its own `lastmodified`, so it is the better date.
- `secrets/home-manager/users/crs58/secrets.yaml`: `lastmodified` 2026-11-28, last value change 2026-11-15. Commit `59a18bd3c` deleted one key (`cognee-api-key`), which reset the file-wide date for every other key.
- `secrets/shared.yaml`, `secrets/test.yaml`, `secrets/clusters/local/step-ca-sopssecret.enc.yaml`: one commit each changed the recipients and every value's ciphertext together. `74f6d1685` is "sops: narrow operator-credential readers", which `secret-custody-interface` requires to run `sops rotate`; the values did not change.
- 15 commits touched a file without changing a value or its recipients; all are renames (`migrate: move zerotier vars …`), which `--follow` crosses.

Selected signal: per value, the sops `lastmodified` recorded in the earliest revision that carries the value's current ciphertext, skipping a revision in which the recipients changed and every value of a multi-value file was re-encrypted (a data-key renewal).
For a key pair whose public half is committed (`*.pub`, `cert.pem`, `.sops.yaml` anchors, `sops/users/*/key.json`, pinned host keys) the public half's last change is a cleaner signal still, since re-encryption cannot move it.

Failure modes that remain:
1. A value re-encrypted with no change (a `clan vars set` of the same value, a migration that moves a value between stores) reads as a rotation. Not detectable without plaintext.
2. A data-key renewal of a single-value file reads as a rotation. The renewal rule needs at least two values to recognise it. No such renewal was found in history; clan never runs `sops rotate`.
3. `lastmodified` is the encrypting client's clock.
4. A value rotated at its issuer but not in the repository is not seen. Such a value is a broken deployment, which other monitoring surfaces.
5. Without git history (a store-path copy of the flake), only the file-wide `lastmodified` is available. That is exact for single-value files and an upper bound for multi-value files.

No declared date is needed for anything in the encrypted tree.
Twelve secrets outside it have no repository signal: GitHub Actions repository secrets (GitHub reports their update time through `gh secret list`), the public halves above (git history of the public half), and the OpenTofu deploy keys and the ZeroTier metrics token (no signal).

## Q2. What do the standards say, and what changes because the repository is public?

The full sourcing is in design.md D5 and the table there.
In short:
- NIST SP 800-57 Pt 1 Rev 5 Table 1 caps most key types at one to two years, signature keys at one to three.
- Google says to rotate service-account keys at least every 90 days, and AWS Security Hub IAM.3 checks for 90 days.
- NIST SP 800-63B-4 forbids periodic changes of memorized passwords.
- Cloudflare, Hetzner, GitHub (App keys, webhooks, OAuth secrets), Nix and sops give no interval at all.
- NIST 800-57 §5.3.1 warns that frequent manual re-keying can raise exposure.

Public repository: every ciphertext ever pushed stays readable to anyone, in forks, clones and GitHub's caches, and a rewrite does not withdraw it. GitHub's own guidance is to rotate rather than rewrite.
age's X25519 recipient is a static key, so whoever holds a reader key at any later time decrypts every value ever encrypted to it.
NIST IR 8547 (final, October 2026) names harvest-now-decrypt-later and deprecates classical key establishment after 2030.

Three consequences:
- Rotating a reader key protects only values written after the rotation.
- A reader removed from a file still holds every value that was in the file while it was a reader.
- So the protective act is replacing the value at its issuer. An interval bounds how long a harvested copy stays useful, which matters more in a public repository than a private one.

Applied to history: 49 live values are still readable by a key that is no longer their reader.
- 48 of them are readable by the retired `&dev` key (`age1js028x…`, "sops-dev-ssh in Bitwarden", retired at `74f6d1685`).
- Others are readable by the retired `&orb-nixos` and old `&stibnite` keys, by `&ci` and `&blackphos`, and by the three family members' keys, which were narrowed off the operator files on 2026-11-16.
- `secret-custody` records that residual exposure as accepted when the readers were narrowed without rotating.

## Q3. Where does the metadata live?

Options considered:
- (a) A `rotation` field on `vanixiets.secrets.<name>`. This is per host. Shared generators would repeat it on every host. The clan-core service generators (`openssh`, `tor_tor`, `zerotier-*`, `user-password-*`, `emergency-access`, `wifi.fleet`) have no seam entry. The legacy tree, clan secrets and GitHub Actions secrets have no seam at all.
- (b) One flake-level registry keyed by secret, with each entry written in the file that defines the secret, since every file under `modules/` is a flake-parts module.
- (c) One central file. Simplest, but it drifts away from the definitions.

Chose (b).

## Q4. How are due dates computed and shown?

Due-ness needs the clock and the git history, and the flake source carries neither, so no evaluation, build or check can establish it.
The cheapest mechanism that can is a flake app run from the checkout: `nix run .#secret-rotation-report`.
A scheduled reminder adds one fact on top: that the operator hears about a due batch without running the report.
That is worth building only if the report turns out to be forgotten. It is left as a question.

## Q5. How are batches formed?

- One batch per place: one console account, or the clan regenerate-and-deploy procedure.
- Inside the clan batch, generators are grouped by the hosts whose machine keys are readers, so that one deploy per host set covers them.
- Inside an issuer batch, credentials the issuer can hold two of at once are replaced before the old one is revoked. The others are staged first and switched in one step.

## Questions for the operator

The questions, each with a recommendation, are listed under design.md "Open Questions".
