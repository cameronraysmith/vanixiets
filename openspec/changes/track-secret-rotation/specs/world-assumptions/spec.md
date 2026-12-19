## ADDED Requirements

### Requirement: A393 — Every commit pushed to the public repository stays readable to anyone indefinitely

It is true, independent of what this fleet builds, that every commit pushed to `cameronraysmith/vanixiets`, secret files included, can be read by anyone and kept by anyone who cloned or forked the repository or reads GitHub's cached views, and that rewriting the repository's history does not withdraw a copy already taken.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: `gh repo view cameronraysmith/vanixiets --json visibility` returned `PUBLIC` on 2026-11-28; GitHub's "Removing sensitive data from a repository" (read 2026-11-28) states that after a rewrite "the commits with sensitive data may still be accessible elsewhere: In any clones or forks of your repository; Directly via their SHA-1 hashes in cached views on GitHub", and that for a secret "as a first step you need to revoke and/or rotate that secret".

#### Scenario: Read on 2026-11-28

- **WHEN** the repository's visibility and GitHub's guidance were read on 2026-11-28
- **THEN** the repository was public and the guidance stated that rewritten commits remain in clones, forks and cached views

#### Scenario: The repository is made private

- **WHEN** the repository's visibility is no longer `PUBLIC`
- **THEN** this assumption is void for commits pushed afterwards only, and the `secret-rotation` intervals adjusted for public exposure must be re-decided for secrets first written after that commit; commits pushed before it stay covered

### Requirement: A394 — A reader key recovers every value ever encrypted to it

It is true of every age recipient type this fleet uses or considers (X25519, SSH and the post-quantum hybrids), independent of what this fleet builds, that a key which was a reader of a secret file at some commit recovers that commit's secrets at any later time, whether or not it is a reader today.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: C2SP age v1, "X25519 recipient stanza": a new ephemeral share per stanza is combined with the recipient's static identity (`X25519(identity, ephemeral share)`), so the identity alone suffices to unwrap the file key; the absence of forward secrecy for stored files is inferred from that construction, which the spec does not state in those words. NIST IR 8547 (final, October 2026) §1 names "harvest now, decrypt later" and Table 4 marks finite-field and elliptic-curve key establishment "Deprecated after 2030 … Disallowed after 2035". The throwaway-key experiment of 2026-11-28 (sops 3.13.3) showed `sops updatekeys` rewriting every recipient stanza while leaving each value's ciphertext unchanged, so a removed reader's old stanza still unwraps the unchanged value in earlier commits.

**Commentary**: none of these types is forward-secret. A hybrid identity also unwraps with its static private key alone (age `pq.go`, `HybridIdentity.unwrap`), so a later holder of a post-quantum reader key still decrypts the commits it read; the hybrids differ from X25519 only in resisting a quantum computer (A590). For X25519 this is classical elliptic-curve key establishment, which NIST plans to deprecate after 2030.

#### Scenario: Read and tested on 2026-11-28

- **WHEN** the age specification and NIST IR 8547 were read, and `sops updatekeys` was run on scratch files, on 2026-11-28
- **THEN** the construction and the experiment agree that removing a reader leaves earlier commits recoverable with its key

#### Scenario: Readers move to a forward-secret recipient type

- **WHEN** every secret file's readers are of a recipient type whose specification states resistance to recovery of past files by a later holder of the key
- **THEN** this assumption is void for files encrypted only to that type, and the `secret-rotation` requirement `A value a removed reader still holds is due` must be re-decided for them

### Requirement: A589 — sops wraps a file's data key once per reader, accepts classical and post-quantum readers together, and keeps the data key when readers change

It is true of sops 3.13.3, the version this fleet locks, independent of what this fleet builds, that it wraps a secret file's data key separately for each reader, accepts classical and post-quantum readers in one file, and keeps the data key when `sops updatekeys` changes the readers.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Commentary**: each reader's wrapping is its own age encryption, so any one reader recovers the data key and every value in the file; `age1pq1…` readers and `AGE-SECRET-KEY-PQ-1…` identities are read natively and `age1tagpq1…` readers go to age's plugin protocol, whose stanza A688 describes; only `sops rotate` renews the data key.

**Evidence**: sops v3.13.3 `age/keysource.go`: `MasterKey.Encrypt` calls `age.Encrypt` with the one recipient of its master key (lines 163-197), `parseRecipient` maps `age1pq1` to `age.ParseHybridRecipient` (491-492) and any other `age1…` with a second `1` to `plugin.NewRecipient` (498), and `parseIdentity` maps `AGE-SECRET-KEY-PQ-1` to `age.ParseHybridIdentity` (566-567). sops-nix `d797e27` builds against sops v3.13.3, and nixpkgs `0324824d` carries sops 3.13.3. age itself refuses to encrypt one file to both kinds (`age.1.ronn`, "Native keys"). The throwaway-key probe of 2026-12-04 with sops 3.13.3 and age 1.3.2 wrote one file with a post-quantum and a classical reader, decrypted it with each identity alone, and found a value's ciphertext byte-identical before and after `sops updatekeys`. The probes of 2026-12-06 with sops 3.13.3 and age 1.4.0 (`logs/pq-probes-age14-sops-rotate-20261206-162330.log`, `logs/pq-probes-age14-sops-mixed-20261206-162341.log`, `logs/pq-probes-age14-sops-encrypt-20261206-162316.log`) found the same, and also the data key recovered from the stanza unchanged by `updatekeys` and new after `sops rotate`, and the tagged stanza's version following the `age-plugin-tagpq` first on `PATH`.

#### Scenario: Read and probed on 2026-12-04

- **WHEN** the sops source at v3.13.3 was read and the throwaway-key probe was run on 2026-12-04
- **THEN** they agree that a mixed file is accepted, that each reader alone recovers it, and that `updatekeys` keeps the data key

#### Scenario: Probed again under age 1.4.0 on 2026-12-06

- **WHEN** the throwaway-key probes were run on 2026-12-06 with sops 3.13.3 and the fleet's age 1.4.0 first on `PATH`
- **THEN** a mixed file was accepted and each reader alone recovered it, `updatekeys` kept the data key and `rotate` renewed it, and sops wrote `mlkem768p256tagv2` for a tagged reader with age 1.4.0's plugin and `mlkem768p256tag` with age 1.3.2's

#### Scenario: The locked sops moves or changes its wrapping

- **WHEN** the sops version in the locked nixpkgs or in sops-nix's `go.mod` differs from 3.13.3, or sops refuses a file with both kinds of reader, or `sops updatekeys` changes a value's ciphertext
- **THEN** this assumption is void until re-read at the new version, and the `secret-rotation` requirements `A secret file with any classical reader key is classical` and `A value a classical reader key could read stays exposed until it is replaced` lose the argument that rests on it

### Requirement: A590 — A value committed under a classical reader key is open to a future quantum computer, and one under only post-quantum reader keys is not

It is true, independent of what this fleet builds, that a quantum computer would recover every value ever committed to a public repository under a classical reader key, and believed that age's hybrid reader keys keep it from recovering a value encrypted only to them.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Commentary**: the recovery holds whatever readers the file has afterwards and whether or not the classical private half was destroyed, because the public half is in every revision; the hybrid combines X25519 with ML-KEM-768.

**Evidence**: age README (checkout `27282b6`, v1.4.0), "Legacy non-PQ keys": "If a file encrypted with legacy non-PQ keys is public or anyway recorded by an attacker, you should assume its contents could become compromised in the future regardless of whether it is re-encrypted now"; `age.1.ronn`, "Native keys": "The post-quantum hybrid keys are secure against future quantum computers". Every revision of this repository records its readers' public halves (A393). NSA's press release of 2 December 2026: "Adversaries are already collecting encrypted information to decrypt once the capabilities become available".

#### Scenario: Read on 2026-12-04

- **WHEN** age's README and manual page and NSA's press release were read on 2026-12-04
- **THEN** they state that classically encrypted published files should be assumed compromised in the future and that the hybrid keys are designed to resist quantum computers

#### Scenario: A practical attack on ML-KEM-768 is published

- **WHEN** a practical attack on ML-KEM-768, or on age's hybrid construction, is published, or age withdraws its claim for the hybrid keys
- **THEN** this assumption is void for post-quantum reader keys, and the `secret-rotation` requirement `The post-quantum move is a dated batch whose progress the operator can see` loses the argument that a replaced value is protected

### Requirement: A591 — clan-core's clan-cli and ssh-to-age generate only classical keys, and clan accepts imported post-quantum keys

It is true of clan-core `78d5de2`'s own clan-cli package, with the age 1.3.2 it bundles, and of ssh-to-age 1.3.0, the versions this fleet locks, independent of what this fleet builds, that both generate only classical keys, and that clan accepts a post-quantum key generated elsewhere.
A requirement relying on this assumption SHALL name it.

**Commentary**: clan-core's clan-cli generates user and machine keys with `age-keygen` and no flag, from the age 1.3.2 its wrapper puts ahead of the caller's `PATH`, so they are classical whatever age a host installs, while its recipient pattern, key-file parsing, public-key derivation, `key.json` round trip and sops encryption accept a post-quantum key. The fleet does not run that package as clan-core builds it: `pkgs/by-name/clan-cli` overrides its age with the locked nixpkgs' 1.4.0, whose `age-keygen` makes post-quantum keys by default, and `checks.x86_64-linux.clan-cli-age` holds every consumer to that package, so whatever relies on the keys the fleet's clan generates relies on that override and its check, not on this assumption. How clan's sops reaches age plugins is A690. ssh-to-age converts an Ed25519 key to an X25519 key.

**Evidence**: clan-core `78d5de2`: `clan_cli/secrets/sops.py:380` and `clan_lib/vars/secret_modules/age.py:319` run `age-keygen` without `-pq` through `nix_shell(["age"], …)`, and `clan_lib/vars/secret_modules/sops.py:75` generates a new machine key through the former; the clan-cli wrapper's script prepends its age 1.3.2 to `PATH` and sets `CLAN_PROVIDED_PACKAGES=age:git:nix`, so `nix_shell` runs that `age-keygen`. The probe of 2026-12-04 exercised clan's recipient pattern, key-file parsing, `age-keygen -y`, the `key.json` round trip (a 1959-character public key) and `sops_run` encryption and `updatekeys` with a post-quantum key, outside the wrapper's tools, and all accepted it. The probe of 2026-12-06 under the wrapper's `PATH` (`logs/pq-probes-age14-clan-20261206-162539.log`) got a 62-character `age1` key from `generate_private_key`, encrypted through `sops_run` to a post-quantum and a tagged reader, and decrypted with a tagged stand-in identity. A full `clan vars generate` with imported keys was not run. ssh-to-age v1.3.0 `convert.go` converts the Ed25519 key to Curve25519 and encodes it as an `age1` recipient; the probe of 2026-12-06 (`logs/pq-probes-age14-keygen-20261206-162600.log`) got a 62-character `age1` key and an `AGE-SECRET-KEY-1` identity from a throwaway Ed25519 key.

#### Scenario: Read and probed on 2026-12-04

- **WHEN** clan-core `78d5de2` and ssh-to-age v1.3.0 were read and clan's handling of a post-quantum key was probed on 2026-12-04
- **THEN** key generation was classical and every other step probed accepted the post-quantum key

#### Scenario: Probed under the clan-cli wrapper on 2026-12-06

- **WHEN** clan's key generation and `sops_run` were probed on 2026-12-06 under the clan-cli wrapper's `PATH`, with the fleet's age 1.4.0 behind it
- **THEN** key generation was classical, and encryption to post-quantum and tagged readers and decryption with a tagged identity succeeded

#### Scenario: clan-core's clan-cli or ssh-to-age generates post-quantum keys, or clan refuses an imported one

- **WHEN** the locked clan-core's own clan-cli package generates keys with `-pq` or bundles an age that generates post-quantum keys by default, or clan refuses a post-quantum key the repository holds, or the locked ssh-to-age gains a conversion to a post-quantum key
- **THEN** this assumption is void, and the post-quantum move's step that generates identities outside clan and imports them, and the decision whether to derive reader keys from SSH keys, must be re-decided

### Requirement: A592 — A reader key's recorded custody is where its private half lives

It is true of this fleet, though no machine observes it, that the private half of each reader key exists only in the places its key custody records: a file on a disk, the password manager, hardware that never releases its classical half and releases any post-quantum seed only with its PIN, under a PIN policy other than never, or an offline medium.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: none from the machine; the records are the operator's statement and the read-only research of 2026-12-04 (`logs/hardware-rooted-secrets-20261204.md` §1). On that day the operator identity was ssh-to-age of crs58's SSH login key, whose private half was in the password manager and passphrase-encrypted in `~/.ssh/id_ed25519` on stibnite; the identity itself was in `~/.config/sops/age/keys.txt` on stibnite, with two plaintext backups of that file, and was decrypted through the bridge into `/run/secrets` on the six NixOS hosts that bridge cameron. Each other SSH-derived reader key (the people's keys, `&ci`) came from an SSH key pair in a password-manager item, and `&blackphos` from that host's SSH host key. Each NixOS host's machine key was a file installed by clan at `/var/lib/sops-nix/key.txt`, and each darwin host's machine key the same file written by `clan vars upload`. `&admin` was kept offline and in no password-manager item.

#### Scenario: Recorded on 2026-12-04

- **WHEN** the key custody of the reader keys was recorded on 2026-12-04
- **THEN** the operator identity was held in the password manager, in files on workstations and on six NixOS hosts, each machine key in a file on its host, and every SSH-derived reader key wherever its SSH private key was

#### Scenario: A private half is found outside its recorded custody

- **WHEN** a copy of a reader key's private half is found in a place its key custody does not record, such as a backup, another host or a second password-manager item; or, for a key with custody in hardware, a YubiKey identity generated with PIN policy never, or its post-quantum seed found on a disk, for example in a swap or core file, since each decrypt unseals the seed into host memory
- **THEN** this assumption is void for that reader key, and the `secret-rotation` requirement `The operator can see what one stolen key opens` loses its discharge for it until the record or the copy is corrected

### Requirement: A688 — sops reaches a tagged reader through the first `age-plugin-tagpq` on `PATH`, whose age version decides the stanza

It is true of sops 3.13.3 and of age's `age-plugin-tagpq` at 1.3.2 and 1.4.0, independent of what this fleet builds, that sops encrypts to an `age1tagpq1…` reader through the first `age-plugin-tagpq` on `PATH`, and that age 1.4.0's plugin writes a `mlkem768p256tagv2` stanza and age 1.3.2's a `mlkem768p256tag` stanza.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: sops v3.13.3 `age/keysource.go:498` hands every `age1…` recipient with a second `1` other than `age1pq1…` to `plugin.NewRecipient`, which runs the binary `age-plugin-<name>` found on `PATH`; age v1.4.0's `tag/tag.go` `WrapWithLabels` writes the v2 label and tag (read in `logs/yubikey-root-trial-20261204.md`, "Facts this runbook relies on"). The probe of 2026-12-06 (`logs/pq-probes-age14-sops-encrypt-20261206-162316.log`) encrypted to the same `age1tagpq1…` recipient with age 1.4.0's plugin first on `PATH`, giving `mlkem768p256tagv2` by `age-inspect`, with age 1.3.2's first, giving `mlkem768p256tag`, and with none, failing with `Could not generate data key`.

#### Scenario: Probed on 2026-12-06

- **WHEN** sops 3.13.3 encrypted to one `age1tagpq1…` recipient with age 1.4.0's, then age 1.3.2's, then no `age-plugin-tagpq` first on `PATH`
- **THEN** it wrote `mlkem768p256tagv2`, then `mlkem768p256tag`, then failed

#### Scenario: The plugin lookup or the stanza changes

- **WHEN** the locked sops wraps tagged readers without a plugin, finds the plugin other than on `PATH`, or the age that supplies the plugin moves to a version that writes another stanza
- **THEN** this assumption is void, and the dev-shell age of task 7.13 and the tools on `PATH` of D18 must be re-decided

### Requirement: A689 — `AGE_PQC_REQUIRED` stops the age command-line tool, not sops, from encrypting to a classical reader

It is true of age 1.4.0 and sops 3.13.3, independent of what this fleet builds, that `AGE_PQC_REQUIRED` set to `ALLOW_ONLY_DECRYPT` or `YES` makes the age command-line tool refuse to encrypt to a classical recipient, and that sops encrypts to a classical reader whatever the variable holds.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: age v1.4.0 reads the variable only in `cmd/age/pqc.go`, the command-line tool, not in the library sops 3.13.3 links (age v1.3.1). The probe of 2026-12-06 (`logs/pq-probes-age14-sops-mixed-20261206-162341.log`): with `AGE_PQC_REQUIRED=ALLOW_ONLY_DECRYPT`, `age -r` to a classical recipient exited 1 with "refusing to encrypt to recipients that are not post-quantum" and wrote no file; with `AGE_PQC_REQUIRED=YES`, `sops -e --age` to the same recipient exited 0 and wrote a classical stanza.

#### Scenario: Probed on 2026-12-06

- **WHEN** the age command-line tool and sops each encrypted to one classical recipient with `AGE_PQC_REQUIRED` set
- **THEN** the age tool refused and sops encrypted

#### Scenario: sops starts honouring the variable

- **WHEN** the locked sops, sops-nix or clan reads `AGE_PQC_REQUIRED`, or refuses a classical reader by itself
- **THEN** this assumption is void, and the `secret-rotation-interface` requirement `The structural check ties every reader key in the tree to an entry` is no longer the only control that keeps a classical reader out of a sops file

### Requirement: A690 — clan-core's clan-cli runs sops with its bundled age's tagged-reader plugin and its own nixpkgs' plugins, and drops flake-reference plugins

It is true of clan-core `78d5de2`'s own clan-cli package, independent of what this fleet builds, that it runs sops with the `age-plugin-tagpq` of the age it bundles, 1.3.2, and each plugin named in `clan.secrets.age.plugins` from clan-core's nixpkgs, both ahead of the caller's `PATH`, and passes no flake-reference plugin to sops.
A requirement relying on this assumption SHALL name it.

**Commentary**: the fleet's clan is that package with the fleet's age 1.4.0 in place of 1.3.2 (`pkgs/by-name/clan-cli`, held by `checks.x86_64-linux.clan-cli-age`), so its sops finds age 1.4.0's `age-plugin-tagpq` and writes `mlkem768p256tagv2`; whatever relies on the stanza the fleet's clan writes relies on that override and its check, not on this assumption. Named plugins still resolve in clan-core's nixpkgs and flake-reference plugins still do not reach sops, which the empty plugin list relies on.

**Evidence**: the clan-cli wrapper's script prepends its age 1.3.2 to `PATH`. `clan_lib/nix/shell.py:219-264` prepends sops and each named plugin, resolved in the wrapper's runtime-deps nixpkgs (age-plugin-yubikey 0.5.1), as a fixed `env PATH=…`; `sops_run` (`clan_cli/secrets/sops.py:296-308`) runs that inside `nix shell <reference>` for a flake reference, and the fixed `PATH` replaces the one `nix shell` built. The probe of 2026-12-06 (`logs/pq-probes-age14-clan-20261206-162539.log`) printed each command and the `PATH` sops ran with: clan wrote `mlkem768p256tag` with no plugin named, with `age-plugin-yubikey` named, which put 0.5.1 first, and with a flake reference to age 1.4.0, whose `age-plugin-tagpq` was not on that `PATH`; with nothing named, sops found age-plugin-yubikey 0.6.0 on the caller's `PATH`.

#### Scenario: Probed under the clan-cli wrapper on 2026-12-06

- **WHEN** clan's `sops_run` encrypted to a tagged reader under the wrapper's `PATH`, with no plugin named, with `age-plugin-yubikey` named, and with a flake reference to age 1.4.0
- **THEN** each wrote `mlkem768p256tag`, the named plugin resolved to clan's 0.5.1, and the flake-reference plugin did not reach sops

#### Scenario: clan changes how its sops finds plugins

- **WHEN** the locked clan-core's own clan-cli package bundles another age, resolves named plugins elsewhere than clan-core's nixpkgs, or passes flake-reference plugins through to sops
- **THEN** this assumption is void, and the plugin wiring of task 7.2 and the empty-plugin-list check must be re-decided

### Requirement: A691 — age-plugin-yubikey 0.6.0 decrypts both tagged stanza versions on the key, prompts for the touch only by its LED, and fails closed without the key

It is true of age-plugin-yubikey 0.6.0 on a YubiKey with firmware 5.7.4, called by sops 3.13.3, independent of what this fleet builds, that it decrypts both `mlkem768p256tagv2` and `mlkem768p256tag` stanzas, that under touch policy `always` nothing but the key's LED asks for the touch, and that with the key absent sops fails to decrypt.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL lose its discharge once the violation below is observed.

**Evidence**: observed in the trial at one key on 2026-12-06 (`logs/yubikey-root-trial-result-20261206-173542.md`, following `logs/yubikey-root-trial-20261204.md`), PIN policy `once`: a `mlkem768p256tagv2` stanza written under age 1.4.0 and a `mlkem768p256tag` stanza written through age 1.3.2's plugin each decrypted with one PIN and one touch; the first decrypt failed after 26 s with no touch given and no on-screen prompt; with the key unplugged sops failed to get the data key and exited 128. Before the trial it was known from source only (`src/native/mlkem768p256tag.rs:196-197`).

**Commentary**: the PIN cache across sops processes was not isolated by the trial and is not part of this assumption (design, open question 3).

#### Scenario: Observed on 2026-12-06

- **WHEN** sops decrypted, on one YubiKey, a file with each tagged stanza version, once without a touch and once with the key unplugged
- **THEN** both versions decrypted, the untouched decrypt failed after 26 s with no prompt on screen, and the unplugged decrypt failed closed

#### Scenario: The plugin, sops or firmware changes

- **WHEN** a later age-plugin-yubikey, sops or YubiKey firmware stops decrypting either stanza version, shows an on-screen touch prompt, or decrypts with the key absent
- **THEN** this assumption is void, and the design's acceptance line that every reader of a tagged stanza reads both versions, and the person steps at a key, must be re-checked on the key

### Requirement: A730 — Whoever controls a rented host's hosting account reads that host's disk and memory

It is true of a rented host, independent of what this fleet builds, that whoever controls the hosting account it runs in, the provider's staff or anyone holding the account's credentials or API token, can read its disk and memory, and so reaches whatever its root reaches, its machine key at `/var/lib/sops-nix/key.txt` and every secret that key decrypts included.
A requirement relying on this assumption SHALL name it.

**Commentary**: the rented hosts are cinnabar and magnetite on Hetzner Cloud and, once provisioned, electrum on Hetzner Cloud and galena and scheelite on Google Compute Engine. The Hetzner API token, the clan secret `hetzner-api-token` (`sops:hetzner-api-token`, class `cloud-admin`), is therefore a credential that reaches every Hetzner host's secrets, and the GCP service-account key (`sops:gcp-service-account-json`) every GCP host's. The registry records no `unlocks` for this reach: `unlocks` names the reader keys whose private halves the entry's own files hold (D16), and the reader-key rule of D3 reads it to demand post-quantum readers on those files, whereas the token holds no key and reaches a machine key by acting at the provider, not by decrypting anything. Encrypting a rented host's disk would not remove the reach, because the key is in the running host's memory and the provider can change the unencrypted boot files before the next unlock; it would protect only a copy of a stopped disk, and every reboot would wait for a person. The rented hosts therefore run unencrypted roots and have no initrd SSH server.

**Evidence**: the Hetzner Cloud API's server actions include `create_image`, `enable_rescue`, `reset_password` and `request_console`, each available to any holder of the project's API token (https://docs.hetzner.cloud/reference/cloud, read 2026-12-18); the QEMU monitor dumps guest memory with `dump-guest-memory`, `memsave` and `pmemsave` (https://www.qemu.org/docs/master/system/monitor.html); cinnabar and magnetite run the QEMU guest agent, which srvos enables for Hetzner's password reset, and keep their machine keys on ZFS datasets with encryption off (`logs/track-secret-rotation/encrypted-hosted-roots-20261218.md`, "What encryption on a cloud VM does and does not protect" and "This repository").

#### Scenario: Read on 2026-12-18

- **WHEN** the Hetzner Cloud API's server actions and the configurations of cinnabar and magnetite were read on 2026-12-18
- **THEN** a holder of the project's API token could image a server's disk, boot it into the rescue system, reset root's password through the guest agent and open its console, and each host's machine key was a file on its unencrypted root

#### Scenario: A rented host's secrets stop depending on its provider

- **WHEN** a rented host runs as a confidential virtual machine whose memory and disk its provider cannot read and whose keys are released only after attestation, or moves to hardware the fleet controls
- **THEN** this assumption is void for that host, and its unencrypted root and the reach of its provider's `cloud-admin` credential over its secrets must be re-decided

## MODIFIED Requirements

### Requirement: Grounded vocabulary for behavioral requirements

The corpus SHALL provide one designation record per content term this repository's `behavioral`-stratum requirements use, recording the term, the sense in which it is used when a term carries more than one, the world phenomenon it denotes, and whether that phenomenon is world-only, shared with the machine, or machine-only.
A term found to denote two distinct phenomena within this repository's vocabulary SHALL be recorded as two rows rather than collapsed into one.

#### Scenario: The designation records are read

- **WHEN** the designation records are read
- **THEN** they are the rows of this table, one per term and sense

| Term | Sense | World phenomenon it denotes | Status |
|---|---|---|---|
| session | autonomous | a bounded episode during which an agent acts without a human present to answer a prompt | world-only |
| session | Pi-persisted | Pi's own stored record of a run (a session file, or the absence of one under `--no-session`) | machine-only |
| package | fleet | a named unit of externally sourced code with recorded provenance (commit, hash, license) this fleet vets before use | world-only |
| package | nix | a Nix derivation output with a store path | machine-only |
| policy | fleet | the organization's decision about which mutations are acceptable, independent of what enforces it | world-only |
| policy | machine | the running decision core (permission-gate, or the first-party pure core) that classifies a tool call | machine-only |
| `@` | Pi | Pi's own path-prefix sigil in its path-resolution grammar | machine-only |
| `@` | jj | jj's revset symbol for the current working-copy commit | machine-only |
| mutation | world | an irreversible-to-a-person change made to a file or a repository someone maintains | world-only |
| mutation | machine | the specific tool-call class the policy core classifies (`edit`, `write`, a semantic HTTP verb) | machine-only |
| activation | world | the human act of authorizing a new configuration to take effect on a real machine | world-only |
| activation | machine | the nix-darwin system-profile-link switch a `just activate` run performs | machine-only |
| probe | measurement | the act of interrogating actual repository state to learn something true about it | shared |
| probe | machine | a specific subprocess invocation (for example `jj --ignore-working-copy log ...`) with a literal argv and exit code | machine-only |
| machine | WRSPM | M, whatever executes the program, in this framework's own vocabulary | machine-only |
| machine | fleet | a nix-darwin laptop or cloud server this fleet manages | world-only |
| host | fleet | a physical or virtual machine in the fleet that runs a configuration | world-only |
| host | nix | the build or target platform designation nixpkgs cross-compilation vocabulary uses (`buildHost`/`hostPlatform`) | machine-only |
| interface | WRSPM | the alphabet of phenomena shared between world and machine, at which the specification is stated | shared |
| interface | nix/code | a module option interface, or a TypeScript interface type in extension source | machine-only |
| permission system | — | a native mechanism that gates a tool call pending human interactive approval | world-only |
| dialog | — | an interactive prompt awaiting a human's answer | world-only |
| UI channel | — | the means by which a Pi session can present a dialog to a human at all, independent of whether one is actually present to answer it | world-only |
| repository | recoverability | a version-controlled tree whose history can potentially recover a prior state of a file within it | shared |
| repository | forge-hosted | a version-controlled tree kept on a forge, whose declared outputs a build service can be asked to build | shared |
| history | — | the sequence of recorded prior states a repository's version-control system retains | shared |
| target | — | the file or path a proposed mutation would act on | shared |
| path | — | the string identifying a target's location, in whatever form the tool that opens it accepts | shared |
| untracked file | — | a file present in a repository's working tree that its version-control system has never recorded | shared |
| gitignored file | — | a file a repository's ignore rules exclude from being tracked even if added | shared |
| diagnostic | — | the textual output a probe emits describing the state it found | shared |
| `Hint:` line | — | a trailing advisory line jj appends after certain diagnostics | machine-only |
| configuration root | — | the directory atomic inherits from Pi and treats as the source of its own settings | machine-only |
| extension directory | — | the directory Pi loads extensions from unconditionally once a harness inherits its configuration root | machine-only |
| build service | fleet | a service that evaluates a forge-hosted repository's declared outputs, builds them, and publishes the outcome back to that forge | world-only |
| build service | machine | one running service unit and the state it owns, distinguished by its own user, database, and state directory | machine-only |
| forge | — | the hosted service where a forge-hosted repository lives, which announces its events and displays the outcomes published about it | world-only |
| forge application | — | a registered identity on a forge through which a build service acts, whose installation selection bounds the repositories that identity can see | shared |
| delivery | — | a message a forge sends a build service announcing that something happened in a repository | shared |
| check run | — | a named pass-or-fail outcome a build service publishes on a forge against a repository's commit | shared |
| required check | — | the repository's own forge-side configuration naming which check runs must pass before a change may merge | world-only |
| hostname | service | the public name at which a person reaches a service over the network | shared |
| hostname | host | the name the fleet gives one of its hosts, such as `magnetite`, which a requirement also writes as the host's name or the name of the host | shared |
| certificate | — | the credential that lets a hostname be served over a connection a browser accepts without warning | shared |
| forge credential | — | a secret value that authenticates a build service to a forge, or authenticates a forge's delivery to that service | shared |
| build capacity | — | the finite memory, processor time, and store disk available on one host at one time, shared by everything running on it | world-only |
| operator | — | the person who maintains this fleet's hosts and holds the credentials its services use | world-only |
| suspended state | — | a low-power state in which a host stops running entirely and does nothing further until a wake source rouses it | world-only |
| inactivity | — | an elapsed interval during which no person operates a host's own keyboard, pointer, or panel | world-only |
| wake source | — | a physical or electrical event a suspended host will resume for, such as a control pressed on the machine itself | shared |
| panel | — | the display built into a laptop, which is the surface a person standing at that machine looks at | shared |
| login screen | — | the state in which a host displays a credential prompt at its panel and no person is logged in | shared |
| desktop session | — | the state in which a person is logged in at a host's panel and interacting with a graphical desktop | shared |
| settings panel | — | the interface a desktop offers a person for changing that desktop's own settings, at the machine | shared |
| power source | — | whether a laptop is drawing from mains power or from its own battery | shared |
| telemetry store | — | the one service that keeps the fleet's series and answers queries over them | shared |
| signal | — | a measurable quantity of a host or of a service on it, such as available memory, a unit's restart count, or a pool's health | world-only |
| memory | — | the finite working store a host's processes draw on, whose available and used amounts are signals of that host | shared |
| out-of-memory | — | the event in which the kernel kills a process because its host's memory, or a service's memory ceiling, ran out; an out-of-memory signal counts those events on a host | shared |
| service | — | a program a host runs continuously on behalf of people or of other services, such as the forge, the build service, or the telemetry store | shared |
| source | — | the place on a host a collector reads a signal from, such as the host's own kernel counters or an endpoint on which a service publishes its own signals | shared |
| log record | — | a timestamped text record of one event a host or a service emits, one of the two kinds of telemetry that are not series | shared |
| trace | — | a record of one request's path through one or more services as a tree of timed spans, the other kind of telemetry that is not a series | shared |
| series | — | a named sequence of timestamped measurements of one signal, distinguished by its labels, kept in one database of the telemetry store | shared |
| database | telemetry | a named partition of the telemetry store whose series share one retention and are queried together | shared |
| database | service-state | a relational database a service keeps its own state in, on the host's database instance | machine-only |
| part of a database | — | a table within one of the telemetry store's databases, holding some of that database's series, which can carry a retention of its own that overrides the database's | shared |
| retention | — | the age past which a database's series are no longer kept or returned to a reader | shared |
| envelope | — | the ceilings on memory, disk, and processor share a service may draw on its host, together with its place in the order the kernel kills processes under memory pressure | shared |
| throttle | — | the kernel's slowing of a service once its memory reaches a level set below its memory ceiling, by reclaiming that service's memory before granting it more | shared |
| parallelism | — | the number of tasks a service runs at once | shared |
| memory pressure | — | the condition in which a host's demand for memory exceeds what it has, so the kernel must reclaim or kill | world-only |
| evaluation | build service | the part of a build service's work that computes a repository's declared outputs, which draws the most memory of any work on its host | world-only |
| collector | — | the service on a host that gathers that host's signals and writes them to the telemetry store | shared |
| queued interval | — | measurements a collector has gathered but the telemetry store has not yet accepted | shared |
| gap | — | an interval within a series for which measurements were gathered, or were due to be, but none are stored | shared |
| cardinality | — | the number of distinct series one signal produces | shared |
| writer | database | a person or service permitted to add series to a database | shared |
| writer | reference tree | the one account permitted to change a host's reference tree, held by no person and no agent | shared |
| reader | — | a person or service permitted to query a database's series | shared |
| store credential | — | a secret that authenticates a writer or reader to the telemetry store, or the telemetry store to its object storage | shared |
| object storage | — | the off-host bucket service in which the telemetry store keeps its series' data | shared |
| object data | — | the data the telemetry store keeps in object storage, where its series' data lives | shared |
| local state | — | the files a service keeps on its own host's disk | shared |
| unit | — | a supervised service or job on a host whose running state and restarts the host's supervisor records | shared |
| Omnigent worker | — | a service the fleet runs on behalf of one person to carry out Omnigent agent work, whose unit name carries that person's name | shared |
| person | service | a human being on whose behalf the fleet runs a service, or who uses one | world-only |
| person | account | a human who works under an account on a host | world-only |
| alias | — | a fixed name the fleet assigns one person, stored in place of that person's name | shared |
| failure notice | — | a message on the fleet's notification service telling a person that a named unit on a named host failed | shared |
| notification service | — | the fleet's push-message service, which delivers a message posted to a topic to every device subscribed to it | world-only |
| notifier | — | the job on a host that posts a failure notice to the fleet's notification service when a unit there fails | shared |
| credential | notification service | a secret a publisher presents to the fleet's notification service to be allowed to post to a topic that requires one | shared |
| vendor | — | the organization that publishes the telemetry store's software | world-only |
| release | vendor | a version of the telemetry store's software its vendor publishes; stable when its version carries no prerelease suffix | world-only |
| build | vendor | the packaged program of a release that its vendor publishes, as distinct from a package a channel builds from the vendor's source | world-only |
| channel | — | a nixpkgs branch this fleet pins packages from, which carries a vendor's release some time after the vendor publishes it | world-only |
| usage report | — | data a vendor's software sends back to its vendor about its own installation and use | shared |
| binary cache | — | a service that serves build outputs to hosts that would otherwise build them | world-only |
| web front end | — | the service on a host that terminates connections for its hostnames and forwards them to the services behind it | shared |
| overlay network | — | the fleet's private ZeroTier network, membership of which lets a host reach another host's mesh-only names | world-only |
| store account | — | a named identity the telemetry store authenticates, holding one store credential and one fixed permission to write, to read, or both | shared |
| watched list | — | the fleet's single list of units whose running state and restarts the collector records | shared |
| regulator | — | a check that fails when the property it watches does not hold, whether run when a host's configuration is evaluated or periodically on the host | shared |
| mutant | — | a deliberately broken variant of a configuration or regulator input, used to show that a regulator can fail | shared |
| runtime test | — | an on-demand test that runs services together in a container or a virtual machine and observes their behavior | shared |
| configuration | — | the declared settings from which a host's running system is built and activated | shared |
| kernel | — | the operating-system core of a host, which allocates its memory and kills a process when memory runs out | shared |
| kill preference | — | the weight a process declares for being chosen first or last when the kernel must kill a process for memory | shared |
| compressed swap | — | a swap device held compressed in a host's own memory, into which the kernel moves pages under memory pressure | shared |
| process | — | one running program on a host, identified to a reader only by its program name | shared |
| identifier | per-process | a value a series carries that tells one process apart from another process with the same program name | shared |
| process number | — | the number a host's kernel assigns a process when it starts, which differs for each process started | shared |
| command line | — | the program name and arguments with which a process was started | shared |
| memory floor | — | the least memory a process must hold for the collector to record a series for it | shared |
| storage pool | — | the pool of disks on a host from which every dataset on that host draws its space | shared |
| disk share | — | the portion of a host's storage pool set aside for one service, with a cap on what it may use and an amount held for it | shared |
| automatic snapshot | — | a copy of a disk share's contents a host takes on a schedule, which keeps holding the space it references | shared |
| query language | — | a language in which a reader asks the telemetry store for series, such as PromQL or SQL | shared |
| dashboard | — | the web pages a telemetry store serves through which a reader views its series as panels | shared |
| alert | — | a message on the fleet's notification service telling a person that an alert instance has started firing, is still firing, or has resolved | shared |
| alert rule | — | a named condition over a signal's series, with a severity and a holding time, whose truth on a host means one known failure class is present there | shared |
| alert instance | — | one alert rule's condition holding for one host and one set of labels, from the time it first holds until it resolves | shared |
| severity | — | the urgency an alert rule declares, critical, warning or info, which decides how loudly and how often a person is told | shared |
| evaluator | alerting | the job on magnetite that once a minute checks every alert rule against the telemetry store and posts alerts, each such check being one pass of the evaluator | shared |
| evaluator | build service | the build service's program that performs its evaluation, the first process the kernel kills on magnetite under memory pressure | shared |
| heartbeat | — | the minimum-priority message each completed pass of the evaluator posts, whose absence shows the evaluator has gone silent | shared |
| dead-man | — | the job on cinnabar that raises an alert when no heartbeat has reached the notification service for 10 minutes | shared |
| topic | — | a named channel on the fleet's notification service to which a publisher posts and from which every subscribed device receives | shared |
| alert budget | — | the number of firing alerts and failure notices, info alerts excluded, that may be posted in a rolling 24 hours across the fleet and from any one laptop before the excess is itself reported | shared |
| agent | — | software that works under an account on a person's behalf, without that person present | world-only |
| account | world | the standing under which a person, or an agent acting for a person, works on a host, with its own private home and its own credentials | shared |
| account | nix | a `users.users.<name>` declaration in a host's configuration | machine-only |
| private home | — | an account's own directory on a host, which no other account without administrative authority can read | shared |
| reference repository | — | a copy of an upstream project's source kept on a host so that accounts there can read it, as opposed to a repository someone maintains | shared |
| reference tree | — | the one location on a host holding every reference repository that host's participating accounts read | shared |
| participating account | — | an account the operator has declared as reading a host's reference tree | shared |
| acquisition request | — | a participating account's ask that a reference repository be added to, refreshed in, or deepened within the reference tree | shared |
| repository-local setting | — | a setting stored inside one repository that names a program git runs as whichever account uses that repository | shared |
| per-account copy | — | a reference repository an account held in its own private home before the reference tree was shared | shared |
| administrator | — | an account on a host that can run any program as any other account on that host | shared |
| failure class | — | a kind of fault a host or a service on it can be in, such as a degraded storage pool or a failed unit, which one alert rule is written to detect | shared |
| condition | alerting | the statement over a signal's series, or over dev-loop records, that an alert rule checks on each pass of the evaluator, and which either holds or does not | shared |
| holding time | — | how long an alert rule's condition must hold on every pass of the evaluator before its alert instance fires | shared |
| publisher | — | a person or service that posts a message to a topic of the fleet's notification service | shared |
| fleet | — | the set of hosts this repository configures, together with the services they run for the people who use them | world-only |
| pass | evaluator | one run of the evaluator over every alert rule, once a minute | shared |
| memory incident | — | an episode of memory pressure on a host, ending in reclaim or in the kernel killing a process | world-only |
| path | alert delivery | the chain of services an alert travels from the telemetry store, through the evaluator and the notification service, to a person's device | shared |
| time zone | — | a region's rule for converting an instant into a person's local clock time, including its daylight-saving changes | world-only |
| always-on host | — | a host the fleet expects to report its memory signal at all times, such as magnetite, whose silence is itself reported | shared |
| dev-loop history | — | the fleet's lasting record of how changes moved through the build service, the merge queue and deploys, kept in the telemetry store's dev-loop database for 365 days | shared |
| dev-loop record | — | one entry of the dev-loop history describing one event: an attribute's outcome in a build, a finished build, a batch event or a deploy | shared |
| build | build service | one run of the build service over one commit of a forge-hosted repository, from the time the build service accepts it until it finishes | shared |
| attribute | — | one declared output of a forge-hosted repository that a build evaluates and builds, and whose outcome the build service records | shared |
| derivation | — | the recipe from which one attribute's output is built, named by a store path, so that the same derivation in two builds means the same inputs | shared |
| outcome | — | how an attribute ended in one build: passed, failed on its own, failed because something it depends on failed, was cancelled, or was abandoned | shared |
| commit | — | one recorded state of a forge-hosted repository's history, named by its hash | shared |
| pull request | — | a proposed change to a forge-hosted repository, which the build service builds before the change may merge | shared |
| merge queue | — | the service that groups approved pull requests into batches, builds each batch and lands the batches that pass | shared |
| batch | — | a group of pull requests the merge queue builds and lands together | shared |
| batch event | — | one of the five transitions the merge queue announces for a batch: formed, built, landed, bisecting and done | shared |
| deploy | — | one activation, in the machine sense, of a configuration on a host, including the one each NixOS boot performs | shared |
| deploy record | — | the entry a host writes at each deploy naming the host, the closure it activated, the closure it replaced and the time | shared |
| closure | host | the complete built system a configuration produces for one host, identified by its store path | shared |
| closure | home | the complete set of built files and programs one account's home configuration produces, which a cloud session's setup step fetches from the binary cache and activates without producing it | shared |
| collected host | — | a host whose deploy records a collector ships to the telemetry store: magnetite, cinnabar, pyrite and stibnite | shared |
| error text | — | the free-form message the build service keeps when an attribute or a build fails, which can carry compiler output and repository content | shared |
| message body | — | the free text of a log record, as distinct from the named fields parsed out of it | shared |
| free text | — | any value whose content is not drawn from a fixed or bounded set, such as an error message or a whole log line | world-only |
| flaky attribute | — | within a window, an attribute whose one derivation both passed and failed on its own in builds there | shared |
| abandoned attribute | — | an optional attribute the build service stopped waiting for once the required attributes had settled, which this fleet's patch to it marked with fixed error text until 2026-11-25; stored rows from before then still carry it | shared |
| formation-to-land | — | for one batch, the interval from the merge queue forming it to the merge queue announcing it done | shared |
| queue wait | — | for one build, the interval from the build service accepting it to the build starting | shared |
| event | dev-loop | one occurrence in the dev loop, such as an attribute finishing, a build finishing, a batch transition or a deploy, that one dev-loop record describes | shared |
| field | — | one named value a dev-loop record or a source's entry carries | shared |
| credential | service database | a password or other secret that authenticates a reader to a service's own relational database | shared |
| credential | Linear | a key that lets an agent act in one of the operator's Linear workspaces, kept in a secret file that only the readers named for it can open | shared |
| agent host | — | a host of the fleet that runs a collector of its own, which gathers that host's signals and sends them on to the telemetry store | shared |
| provisioned host | — | a host of the fleet that currently exists and runs, as opposed to one that is only configured and is created on demand | world-only |
| ingress | — | the part of magnetite's collector that alone accepts other hosts' signals and writes them to the telemetry store | shared |
| collection certificate | — | the credential each agent host presents to the ingress, issued by the fleet's own collection authority, without which the ingress refuses the connection | shared |
| laptop | — | a portable host of the fleet, such as pyrite, that sleeps, travels and is powered off in ordinary use, so that its silence is not a fault | world-only |
| file system | — | a mounted dataset of a host's storage pool, whose used and free space are signals of that host | shared |
| disk health | — | the condition a physical disk reports about itself, such as a critical warning, its wear, its spare capacity and its media errors | shared |
| back-pressure | — | the ingress refusing signals for a while because it cannot pass them on, which the sending collector answers by keeping them and trying again | shared |
| notifier instance | — | one run of the notifier for one failed unit on one host, which the host's supervisor records as a unit of its own | shared |
| identifier | collector start | a value the collector's signals about itself carry that differs at each start of the collector | shared |
| owner | — | the person an Omnigent worker runs for, whose name the worker's unit name carries | world-only |
| collection | — | a collector's continuing gathering of its host's signals | shared |
| job | — | a unit that runs to completion each time it is started, by a timer or by another unit's failure, such as a regulator or the notifier | shared |
| expected host | — | for one alert rule, a host from which the fleet expects its signal: every collecting host, or for the disk-health rules each collecting host with a disk-health source | shared |
| silent | — | of a host or a job, having sent nothing it is expected to send for a stated time: a host no memory signal, the evaluator no heartbeat | shared |
| day | — | a UTC calendar day, the period the reconcile compares | shared |
| watch service | — | a monitoring service run by a third party outside the fleet, healthchecks.io, that expects a ping from the dead-man at a set period and emails the operator when one is late | world-only |
| ping | — | the request the dead-man sends the watch service at the end of a run in which it found the path working, which the watch service counts as the dead-man being alive | shared |
| email | — | a message the watch service sends to the operator's mailbox, delivered by a mail provider that runs on no host of the fleet | world-only |
| dashboard service | — | the service at its own hostname through which an admitted person views the fleet's signals and the dev-loop history, as distinct from the dashboard the telemetry store itself serves | shared |
| view | — | one named page of the dashboard service, holding charts over one subject, committed to the repository | shared |
| chart | — | one plot or table within a view, drawn from one query of the telemetry store | shared |
| dashboard group | — | the group of people the identity provider lets into the dashboard service | shared |
| admitted person | — | a person the identity provider has let into the dashboard service as a member of the dashboard group | shared |
| identity provider | — | the service that authenticates the fleet's people and tells another service who they are and whether to let them in, Kanidm here | shared |
| browser | dashboard | the program on a person's own device through which the person views the dashboard service | world-only |
| browser | relay | the program on a host of the fleet, Helium, in which the person works with their own browser profiles, signed-in sites and browser extensions such as the password manager | shared |
| browser profile | — | one separate set of a browser's signed-in sites, browser extensions and their settings, of which a person may keep several in one browser | shared |
| browser extension | — | a program a browser profile runs alongside the pages it shows, with the access to them the person grants it | shared |
| password manager | — | the browser extension, Bitwarden here, from which the person fills their stored sign-in details into sites | world-only |
| browser policy | — | a setting imposed on a browser from outside it, which the person cannot change from within that browser | shared |
| relay | — | the part of the agent that listens on the person's host for the relay extension and passes the agent's browser requests to it | shared |
| relay extension | — | the browser extension through which the relay drives tabs of the person's browser, published with each agent release | shared |
| extension folder | — | the one folder in an account's private home from which a browser profile loads the relay extension and into which the relay writes a newer release of it | shared |
| unpacked load | — | the person's act, once in a browser profile, of telling the browser to run a browser extension from a folder on the host rather than from the browser's extension catalogue | world-only |
| extension identity | — | the identifier a browser assigns a loaded browser extension, under which a browser profile keeps that extension's settings and permissions | shared |
| tab | — | one page a browser profile shows, which the person, or an agent through the relay, can open, read and act on | shared |
| browser request | — | an agent's request to open, read or act on a page, carried out in a browser the agent runs for itself or, when the request asks for the relay, in the person's browser | shared |
| release | agent | a version of the agent's software its publisher ships, together with the relay extension of the same version | world-only |
| darwin host | — | an agent host that runs macOS under nix-darwin, stibnite today, whose jobs launchd starts and whose job states and disk health its probe reads, as distinct from the NixOS hosts | shared |
| launchd job | — | a job or service a darwin host's launchd starts from its declaration, whose state, runs and last exit code launchd reports for as long as it is loaded, and of which launchd reports nothing once it is not loaded | shared |
| kept-alive job | — | a launchd job that launchd restarts whenever it stops, so that it is expected to be running whenever its darwin host is awake | shared |
| probe | darwin host | the job on a darwin host that once a minute, while the host is awake, reads each allow-listed launchd job's state and the host's disk health and writes them where the collector gathers them | shared |
| sleep | — | a laptop's suspended state, in which it runs nothing and sends nothing until it wakes | world-only |
| dark wake | — | a brief wake of a sleeping laptop for maintenance, without its panel lit, after which it sleeps again | world-only |
| watched launchd jobs | — | the fleet's single list of launchd job labels whose state, runs and last exit code a darwin host's probe reads, each job on it an allow-listed launchd job | shared |
| secret | — | a value whose disclosure would let someone act as the fleet, its operator, or a person in it | world-only |
| secret file | — | a file in the repository holding secrets, protected so that only its readers can recover them | shared |
| reader | secret file | a key whose holder can recover a secret file's contents | shared |
| operator credential | — | a secret that authenticates the operator to an outside service such as the forge, a DNS provider or a binary cache | world-only |
| operator identity | — | the personal key the operator uses day to day to read secrets | shared |
| recovery key | — | a key whose only use is to regain access to secrets when every other reader is lost | world-only |
| personal key | — | the private key a person holds to read the secrets meant for them | shared |
| machine key | — | the private key a host holds to read the secrets meant for it, distinct from its host key | shared |
| host key | — | the key a host proves its identity with over SSH, which the fleet pins for its hosts | shared |
| public key | — | the non-secret half of a key pair, from which anyone can encrypt to its holder or verify the holder's identity | shared |
| key store | — | the password manager in which the operator keeps people's SSH key pairs | world-only |
| workstation | — | a host a person logs into and works at, and which holds that person's personal key | world-only |
| retired host | — | a host that no longer exists, or a host's earlier hardware after the host was moved to new hardware | world-only |
| maintenance tool | — | a command the operator runs by hand to change the fleet's keys, readers or secrets | shared |
| working tree | — | the files of a repository's checkout on disk, tracked or not | shared |
| automated runner | — | an unattended run on a forge's or provider's machines that holds its own key to read the secrets it needs | shared |
| change | repository | a set of edits proposed to a repository and pushed to its forge for checking before it is accepted | shared |
| reader rule | — | the repository's own statement of which readers each secret file must have | shared |
| procedure | documentation | a sequence of steps the documentation tells a person to perform | world-only |
| documentation | — | the prose the fleet publishes describing how its hosts and secrets are arranged and how to operate them | world-only |
| correspondence | key | the fact that a public key the repository names is the public half of the key the named person or host actually holds | world-only |
| key | — | the secret half of a key pair, or the pair itself, held by a person or a host; qualified as personal key, machine key, host key, recovery key or public key wherever the sense matters | world-only |
| hardware | host | the physical machine a host runs on, which a host can outlive when it is moved to new hardware | world-only |
| item | key store | one named entry in the key store, holding a key pair or a credential and the fields that describe it | world-only |
| command | — | an instruction a person or a maintenance tool runs, named in the documentation or the repository, to act on a host, a secret file or the key store | shared |
| dependency updater | — | the service that looks for newer releases of a forge-hosted repository's dependencies and proposes each update to that repository as an update pull request | shared |
| hosted updater | — | the vendor-operated instance of the dependency updater's software that served this repository before the fleet ran its own, and which runs no update tasks for it | world-only |
| run | dependency updater | one pass of the dependency updater over the repository, started by its schedule or by the operator | shared |
| dry run | — | a run of the dependency updater that performs every step up to writing, records what it would have committed and opened, and writes nothing to the forge | shared |
| dependency | — | an externally sourced component a forge-hosted repository declares at a chosen version, such as a flake input or an npm package | shared |
| release | dependency | a version of a dependency that its upstream publishes, which the dependency updater can propose moving to | world-only |
| declaration | — | the place in a forge-hosted repository that states which version of a dependency it wants, such as a flake input's reference or a package's version range | shared |
| lock file | — | a file in a forge-hosted repository that records the exact versions its declarations resolved to, or a projection of another lock file into the form the build consumes | shared |
| derived pin | — | a declaration the repository requires to equal the version of another dependency rather than choosing its own | shared |
| npm Playwright pin | — | the version the documentation package declares for the npm `playwright` and `@playwright/test` packages, a derived pin | shared |
| Playwright flake input | — | the flake input that provides the Playwright driver and browsers the documentation tests run against, whose driver version the npm Playwright pin must equal | shared |
| consistent commit | — | a commit in which every lock file agrees with the declarations it records and every derived pin equals its source | shared |
| update pull request | — | a pull request the dependency updater opens to move one or more dependencies to newer releases | shared |
| update task | — | a command the repository asks the dependency updater to run in its copy of the repository after it changes a declaration and before it commits | shared |
| allowlist | — | the operator's list of patterns naming the commands the dependency updater may run as update tasks | shared |
| branch | — | a named, movable reference to a commit in a forge-hosted repository, on which a pull request proposes its change | shared |
| push | — | the act of sending commits to a branch of a forge-hosted repository, after which the build service evaluates the new tip | shared |
| follow-up commit | — | a commit pushed to a pull request after its first push to repair what the first push left inconsistent | shared |
| application key | — | the long-lived private key of a forge application, from which short-lived forge credentials for its installation are minted | shared |
| merge authorization | — | a person's act on a pull request that tells the merge queue to land it once its required checks pass, such as applying the queue's label or enabling auto-merge | shared |
| bypass | — | standing on the forge that exempts an identity from a repository's required checks and branch rules | shared |
| dependency dashboard | — | the issue on the forge in which the dependency updater lists the updates it has pending, held or awaiting approval | shared |
| flake input | — | a dependency a forge-hosted repository's flake declares by reference, whose exact version the flake lock file records | shared |
| comment | — | a message a person or service posts on a pull request or an issue on the forge | shared |
| Renovate instance | — | one running copy of the dependency updater's software, writing to the forge under one forge identity; the hosted updater and the fleet's updater are two instances | shared |
| flake-input updater | — | the dependency updater that refreshes the locked revisions of branch-tracking flake inputs, one pull request per input, apart from Renovate | shared |
| branch-tracking flake input | — | a flake input whose declaration names a branch, or no reference at all, so its locked revision moves whenever that branch does | shared |
| cloud session | — | a Claude Code conversation that runs in a container Anthropic hosts, started from claude.ai/code, the command line or another cloud session | shared |
| cloud environment | — | a named definition the operator owns on Anthropic's platform (allowed hosts, variables, setup step) from which cloud sessions start | shared |
| container | — | the virtual machine one cloud session runs in, either freshly built or started from an environment snapshot | shared |
| setup step | — | the shell script a cloud environment defines, which the platform runs as root in a freshly built container after cloning the attached repositories and before the model starts | shared |
| environment snapshot | — | the platform's saved copy of a container's disk after a successful setup step, from which later cloud sessions on the same cloud environment start without running it | shared |
| first prompt | — | the first turn of a cloud session, whose context the model reads before any of its tools runs | shared |
| user context | — | the instructions this repository generates for the operator's agents to follow in every repository they work in | shared |
| skill corpus | — | the named agent skills this repository composes for the operator's agents, first-party and vendored | shared |
| skill | — | one named set of instructions in the skill corpus, which an agent lists in its context and reads in full when it uses it | shared |
| required tool | — | a command-line program a skill tells the agent to run and cannot do its work without | shared |
| agent's shell | — | the shell in which a cloud session's agent runs commands | shared |
| attached repository | — | a repository selected when a cloud session starts, which the platform clones into its container and serves through the GitHub gate | shared |
| repository context | — | the instructions a repository carries for agents working in it, as distinct from the user context | shared |
| harness-owned state | — | the files and programs the platform places in a container and manages itself, such as its launcher settings, its hooks, its synced skills and the Claude Code program | shared |
| GitHub gate | — | the platform's filter on a cloud session's GitHub traffic, which refuses archive, codeload and API requests for repositories not attached to the session and serves anonymous git reads | world-only |
| pinned revision | — | one commit of this repository named by its full hash | shared |
| bootstrap run | — | one execution, inside a container, of the work this repository defines to install the user context, the skill corpus, the required tools and the repository context | shared |
| bootstrap report | — | a record a bootstrap run leaves in the container, stating what it installed, what it could not install and why, readable by the operator from the cloud session | shared |
| controller session | — | a cloud session the operator starts to create other cloud sessions on its cloud environment, change that environment's setup step and read what the other sessions report | shared |
| approval card | — | the prompt the platform shows the operator before it applies a change to a cloud environment that a cloud session proposes | shared |
| operator action | — | an act the operator performs by hand, such as starting a cloud session with a prompt, as distinct from accepting an approval card | world-only |
| Linear workspace | — | a named organisation on Linear in which the operator's issues, projects and documents live, reached with a key that workspace issues | world-only |
| disk | cloud session | the persistent storage of a cloud session's container, which survives into the environment snapshot, as distinct from memory-backed storage that does not | shared |
| interactive terminal | — | a terminal screen a person watches and types into while a program runs, as distinct from a shell that only runs commands and returns their output | world-only |
| clipboard | — | the copy-and-paste buffer of a person's desktop session | world-only |
| main branch | — | this repository's default branch on the forge, whose newest commits the build service builds and publishes, and which a cloud environment that is not pinned follows | shared |
| input source | — | the fetched contents of one flake input at the version the flake lock file records, which evaluating the flake needs before anything is built | shared |
| plugin group | — | a named set of skills, or of agent instructions, that this repository publishes as one installable unit | shared |
| marketplace | — | the catalogue of plugin groups this repository publishes, which a person registers once in a tool to browse and install plugin groups from it | shared |
| apm consumer | — | a person, outside this fleet or in it, who registers the marketplace with apm and installs plugin groups into a project of their own | world-only |
| Claude app | — | Anthropic's Claude Code program or Claude desktop application, in which a person can add a marketplace by the forge name of its repository | world-only |
| Claude user | — | a person who has added the marketplace in a Claude app and installs plugin groups from it | world-only |
| skills CLI | — | the `skills` command-line program (vercel-labs/skills, run as `npx skills`), which clones a repository by its forge name and installs the individual skills it finds there | world-only |
| skills CLI user | — | a person who lists or installs skills from this repository with the skills CLI | world-only |
| evaluator | Nix | the program that computes the derivations a commit's declarations describe: stock Nix, or an alternative implementation such as iets answering to the same command name | shared |
| home configuration | — | the declared settings from which one user's environment on one platform is built and activated, separately from any host's configuration | shared |
| check | — | a test the build service builds for a pull request whose inputs it depends on, publishing its outcome as a check run | shared |
| refactor | — | a change to the repository whose author states that it alters no host's configuration, home configuration, check or runtime test, or only those it names as declared differences | shared |
| declared difference | — | a host's configuration, home configuration, check or runtime test that a refactor names, with its reason, before it is accepted, as one it changes, adds or removes, either certainly or possibly | shared |
| base commit | — | the commit a refactor starts from, against which its effect is judged | shared |
| candidate commit | — | the commit that carries a refactor's edits | shared |
| comparison | refactor | setting the derivations of every host's configuration, home configuration, check and runtime test at a refactor's base commit beside those at its candidate commit | shared |
| evaluation cost | — | the processor time, memory and work an evaluator spends computing one derivation, or the names of a set of them, from a commit's declarations | shared |
| cost measurement | — | one computation, by a fresh evaluator process, whose evaluation cost is recorded together with the evaluator, host and other work running at the time | shared |
| baseline | evaluation cost | the cost measurements of an unchanged commit, kept in the repository, against which a later claim about evaluation cost is compared | shared |
| fleet member | — | an apparatus enrolled by name in the fleet's overlay network and recorded in the host registry: a host, or a phone | shared |
| phone | — | a fleet member a person carries that runs no configuration this fleet builds | world-only |
| host kind | — | whether a fleet member is a NixOS host, a nix-darwin host or a phone, which decides how it is built and reached | shared |
| system | — | the processor architecture and operating system pair a host's configuration is built for, such as x86_64-linux or aarch64-darwin | shared |
| host registry | — | the one record per fleet member, kept in the repository, of its name, system and the other facts about it | shared |
| host fact | — | one property of a fleet member that the host registry records, such as its system, its memory or the account it is deployed as | shared |
| derived fact | — | a host fact computed from other host facts rather than written down | shared |
| fleet pin | — | the literal list of hosts and their kinds kept in the repository apart from the host registry, against which the registry's derived kinds are compared | shared |
| checked host | — | a host whose configuration the fleet's per-host checks evaluate before a change merges | shared |
| enrolled host | — | a host whose name a machine has taken, holding a machine key the fleet's secret store recognises | shared |
| cloud server | — | a rented virtual server at a cloud provider on which a host runs, which exists or not by the operator's decision | world-only |
| cloud machine type | — | a provider's named size of cloud server, which fixes its processors and memory | world-only |
| service role | — | the part a service gives one host or device, such as controller, peer, server or agent, which decides what that member does for the service | shared |
| role membership | — | the set of hosts that play one service role | shared |
| inventory tag | — | a label the operator gives hosts to select them as a group, both for a service role and for deploying several hosts in one command | shared |
| externally joined member | — | a fleet member that joins the overlay network with its own client rather than through the fleet's configuration, today the nix-darwin hosts and the phones | shared |
| state version | — | the release a host's stateful defaults were first set from, fixed when the host is installed and not changed afterwards | shared |
| graph store | — | the program on a host that keeps the fleet's graphs and answers queries and changes to them over the network, OmniGraph on magnetite | shared |
| graph | — | one named body of entities and their relations that the graph store keeps and answers questions about | shared |
| example graph | — | a graph whose content is example data recreated from its published seed, so its loss costs no one's work | world-only |
| seed | — | the published file of example data loaded once into a new example graph | shared |
| graph data | — | everything the graph store keeps for its graphs across restarts: the graphs, their history, their policies and the record of which writer holds them | shared |
| graph data name | — | the name that identifies one body of graph data in either storage location and records the storage format its graphs were created at | shared |
| storage format | — | the version of the on-disk layout the graph store wrote a graph in, which every later release that serves the graph must read | shared |
| entity count | — | the number of entities of a graph as the graph store reports it for its current version | shared |
| stored query | — | a named question declared with a graph, which the graph store answers on request | shared |
| writer | graph store | a running program that holds graph data open for change; the graph store admits one at a time | shared |
| direct writer | — | a writer the operator runs by hand against graph data, outside the graph store's own service | shared |
| writer claim | — | the record a writer leaves in graph data naming itself as its one writer, which any later writer must find absent before it starts | shared |
| stale writer claim | — | a writer claim left behind by a writer that is no longer running | shared |
| crash | — | the end of the graph store's run without its own orderly shutdown, by a kill, a fault or a loss of power | shared |
| boot | — | one period of a host's running between two starts of its operating system | shared |
| serving | — | the state in which the graph store answers for every graph it is configured with and none is blocked | shared |
| blocked graph | — | a graph the graph store is configured with but could not open at its last start | shared |
| storage location | — | where a host's graph store keeps its graph data: that host's disk or a bucket, one at a time | shared |
| bucket | — | a named container of objects at the fleet's object storage provider, Cloudflare R2, reached over the network with a credential | shared |
| disk | host | the storage attached to one host, which survives its reboots and is lost with the host | shared |
| local snapshot | — | a read-only image of graph data as it stood at one instant, kept on the host's disk and lost with it | shared |
| graph backup | — | a copy of graph data made from one local snapshot and held in a bucket away from the host, which survives the loss of the host and its disk | shared |
| runbook | — | the written procedure in the repository's operations docs that the operator follows for a named task | shared |
| recovery notice | — | a low-priority message on the fleet's notification service telling the operator that the graph store cleared a stale writer claim on a named host | shared |
| primary user | — | the person a host belongs to and is set up around, at most one per host, whose account on it is that person's own | shared |
| admin account | — | the one account on a darwin host through which the operator administers it and under which its system-wide steps that act for a user run, which may or may not belong to the host's primary user | shared |
| person-account correspondence | — | the fixed pairing between a person and the one account name under which the fleet keeps that person's home configuration and keys, which for cameron is crs58 and for every other person is the person's own name | world-only |
| private settings | — | the part of a person's home configuration that only that person's own accounts may hold, such as the references to that person's secrets and personal choices | shared |
| fleet description | — | the repository's statement of the fleet's hosts, people, packages and inputs, from which every host and home configuration is built | shared |
| checked system | — | a platform, x86_64-linux or aarch64-darwin, for which the fleet's checks are built | shared |
| feature | fleet | a capability the fleet runs on one or more hosts, such as the build service, the forge or the telemetry store, together with the services and secrets it needs, as distinct from the repository files that declare it | shared |
| secret backend | — | the tool that produces, encrypts, stores and installs the fleet's secrets on its hosts; clan's vars today | shared |
| secret seam | — | the part of the repository that alone translates what features state about their secrets into the secret backend's terms and reads their delivered locations back | shared |
| delivered secret | — | a secret installed on a host at a fixed location, which the services its custody names read at runtime | shared |
| custody | secret | who may read a delivered secret, at which point of a host's activation it is installed, and which units restart when it changes | shared |
| recipe | secret | the program and prompts that produce a secret's value when it is first generated or regenerated | shared |
| generator | clan | clan's declaration of one named group of secret and public files: its recipe, its files' custody and whether hosts share it | machine-only |
| delivery step | — | one change of a refactor that is accepted on its own comparison, so that the refactor lands as several | shared |
| base settings | — | the settings every host of one kind, NixOS or darwin, receives in common from the fleet description, separately from the settings particular to that host | shared |
| agent tooling | — | the coding agents and their supporting tools that a person's home configuration receives together when that person works with agents | shared |
| part | — | one named portion of the base settings or of the agent tooling, holding one concern, which a host's configuration, a home configuration or a check can take without the rest | shared |
| parts list | — | the one statement in the fleet description naming, in order, every part of the base settings of one kind of host, or of the agent tooling | shared |
| member order | — | the order in which a host's or home's list of installed packages, accounts or other entries holds its members, as distinct from which members it holds | shared |
| review binding | — | a key in a person's pull-request dashboard that starts an action on the selected pull request, such as enqueueing it or opening a code review | shared |
| restatement step | — | one delivery step that rewrites the base settings of one kind of host, or the agent tooling, as a parts list, accepted on its own comparison | shared |
| Homebrew entry | — | one tap, command-line formula or application that a darwin host's configuration asks Homebrew to install, listed among the entries of its kind | shared |
| group | — | a named set of accounts on a host, identified by a group id, that grants its members shared access | shared |
| capability | fleet | a service or facility a host provides to people or to other hosts, such as a telemetry store, a reference tree or a provider's network setup | world-only |
| aspect | nix | a named module under `flake.modules.<class>.<name>` that a host configuration imports to take up one capability or shared shape | machine-only |
| cloud provider | — | the company whose infrastructure runs a cloud server, Hetzner Cloud or Google Cloud | world-only |
| network uplink | — | the network interface through which a cloud server reaches the internet | shared |
| dataset | ZFS | a named file system in a host's storage pool, carrying properties such as quota, reservation and whether it is snapshotted | shared |
| install-time declaration | — | the statement of a host's disk layout from which it was installed, which later deploys do not reapply | shared |
| activation step | — | one ordered piece of work a darwin host performs while a new configuration takes effect | shared |
| uid | — | the number by which a host's operating system identifies an account, which that host alone holds and which decides whose files the account owns | shared |
| recorded uid | — | the uid the repository records for an account a person holds on a nix-darwin host, which every deploy of that host asks the host to give the account | shared |
| attached account | — | an account a person holds on a host that the repository records together with that person, as distinct from an account a service uses | shared |
| deploy check | — | a run on a host of the checks a deploy would make before changing anything; on a nix-darwin host (`darwin-rebuild check`) a run whose checks pass goes on to activate the new configuration without setting the system profile | shared |
| rotation | — | the replacement of a secret's value, at its issuer or by the fleet for a secret it generates, after which the old value no longer authenticates, decrypts or signs | shared |
| value | — | the content a secret has at one time; a rotation gives the secret a new value | shared |
| issuer | — | the outside service, or the fleet itself, that makes a secret valid and can revoke it | world-only |
| rotation place | — | where the operator goes to rotate a secret: one account of one issuer, or the fleet's own regeneration of a secret followed by a deploy | shared |
| rotation interval | — | the longest time a secret's value may stay in use after its last rotation before the secret is due, set per kind of secret | shared |
| rotation record | — | the repository's statement, for one secret, of its rotation place, its issuer, its rotation interval or the events that make it due, and its copies | shared |
| last rotation | — | the time a secret's current value was first written to the repository | shared |
| due | — | the state of a secret whose rotation interval has elapsed since its last rotation, or for which an event its rotation record names has occurred | shared |
| removed reader | — | a key that was a reader of a secret file at a commit holding a secret's current value and is no longer one of that file's readers | shared |
| rotation batch | — | the secrets due at one rotation place, with the steps to rotate them in one sitting | shared |
| consumer | — | a service or tool that reads a secret's value to authenticate, decrypt or sign with it | shared |
| copy | — | a second place, in the repository or outside it, that holds the same value of a secret | shared |
| authority | — | a key whose signature the fleet's hosts accept as vouching for another key | shared |
| login password | — | the password a person types to sign in to an account on a host | shared |
| reader key | — | a key that is, or was, a reader of a secret file, identified by its public key | shared |
| classical reader key | — | a reader key whose protection rests on elliptic-curve key agreement alone (age X25519), which a quantum computer would break | shared |
| SSH-derived reader key | — | a classical reader key computed from a person's or a host's SSH key rather than generated for itself | shared |
| post-quantum reader key | — | a reader key whose key agreement combines ML-KEM-768 with a classical method, so that recovering a value needs both broken | shared |
| hardware-held reader key | — | a post-quantum reader key whose classical half is held in hardware that does not release it | shared |
| key custody | — | the places where a reader key's private half lives: a file on a disk, the password manager, hardware that never releases its classical half and releases any post-quantum seed only with its PIN, under a PIN policy other than never, or an offline medium | world-only |
| quantum computer | — | a computer able to recover an elliptic-curve private key from its public half | world-only |
| re-encryption | — | making a secret file readable by a different set of reader keys, and renewing the key that protects its contents, without replacing any secret in it | shared |
| classical-exposed | — | of a value, written to a secret file at a commit when a classical reader key or an SSH-derived reader key was one of its readers, and not replaced since | shared |
| dated batch | — | a named set of replacements of values that shares one target date and one reason, tracked apart from rotation intervals | shared |
| post-quantum move | — | the dated batch that leaves every secret file readable only by post-quantum reader keys and replaces every classical-exposed value | shared |
| target date | — | the date after which a dated batch makes every value it has not finished due | shared |
| risk class | — | the rank of what an outsider could do with a value: act at an issuer directly, be believed as the fleet or read other secrets, act only from inside the fleet, or reach only data obtained separately | shared |

#### Scenario: The terms with two senses are read

- **WHEN** the table is read for terms that carry two senses in this repository
- **THEN** twenty-seven terms carry more than one sense today and are disambiguated by separate rows rather than left to context: `session`, `package`, `policy`, `@`, `mutation`, `activation`, `probe`, `machine`, `host`, `interface`, `repository`, `build service`, `database`, `hostname`, `evaluator`, `person`, `writer`, `account`, `build`, `path`, `credential`, `identifier`, `browser`, `release`, `reader`, `closure`, and `disk`, of which `probe`, `release`, `credential`, `evaluator` and `writer` carry three and every other term two

#### Scenario: A term resolves to two phenomena

- **WHEN** a content term used in a behavioral requirement denotes two distinct phenomena within this repository's vocabulary
- **THEN** this designation table records both senses as separate rows rather than collapsing them into one

#### Scenario: A behavioral requirement uses an unlisted term

- **WHEN** the designation lint finds a content noun in a behavioral requirement that resolves to no row in this table
- **THEN** the noun is either added here as a world or shared phenomenon, or the requirement using it is redirected toward the interface stratum, and neither disposition is applied silently

### Requirement: A121 — A Bitwarden SSH key item carries its key pair in the sshKey fields

It is true of Bitwarden's SSH key item type, independent of what this fleet builds, that `bw get item <name>` for such an item returns JSON whose `.sshKey.privateKey` holds the OpenSSH private key and `.sshKey.publicKey` the public key.
A requirement relying on this assumption SHALL name it.

**Stale**: the workstation key procedure now copies the person's identity file and no longer reads these fields; the assumption is kept, unchanged in substance, for the classical keys derived from Bitwarden SSH items and for `provision-bridge-key`, until the classical readers are removed.

**Evidence**: `justfile` `provision-bridge-key` reads these fields and produced `secrets/bridge/crs58-age-key.enc` and `secrets/bridge/tara-age-key.enc`, whose decrypted keys the NixOS hosts use; the diagnosis of 2026-11-16 confirmed the field names on the operator's vault. This evidence is observational, not from Bitwarden's source; the client choice is being researched separately and may replace `bw`.

#### Scenario: The item shape changes
- **WHEN** the key-store client in use returns the key pair under other fields, or a key item stops carrying the private key
- **THEN** this assumption is void, and the `secret-custody` requirement `A workstation's personal key is derived from the person's SSH key in the key store` loses its documented procedure until the procedure is updated
