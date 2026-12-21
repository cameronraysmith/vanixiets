## RENAMED Requirements

- FROM: `### Requirement: No rule names the retired development key, and every rule names the operator identity`
- TO: `### Requirement: No rule names a retired key, and every rule names the root keys and the recovery key`

## MODIFIED Requirements

### Requirement: No rule names a retired key, and every rule names the root keys and the recovery key

`.sops.yaml` SHALL define no `&dev`, `&admin` or `&admin-user` anchor and no rule SHALL list one; every creation rule SHALL list `*root-stibnite-32720546`, `*root-pyrite-32720759` and `*recovery`; and no tracked file under `secrets/`, `sops/secrets/` or `vars/` SHALL carry an age recipient other than an `age1pq1…` or `age1tagpq1…` one.

#### Scenario: A dev-only key file is tried on every secret
- **WHEN** `sops -d` runs on every tracked file under `secrets/` with `SOPS_AGE_KEY_FILE` holding only the former `&dev`, `&admin` or `&admin-user` identity
- **THEN** every decryption exits non-zero, while a root key or the recovery key decrypts every file and each home-manager file also decrypts with its home's key

#### Scenario: The development key is reintroduced
- **WHEN** a mutant case adds `&dev` back as an anchor
- **THEN** the correspondence check's unclassified-anchor case fails naming `dev`

### Requirement: The `.#darwin` app refuses activation without the host's machine key

Before invoking `nh darwin switch`, the `.#darwin` app SHALL, for a hostname whose `sops/secrets/<host>-age.key/secret` exists in the flake it was built from, compare `age-keygen -y /var/lib/sops-nix/key.txt` with `sops/machines/<host>/key.json`, accepting a second identity only after a recorded post-quantum key, and on a missing file or a mismatch SHALL exit non-zero before activation, naming `clan vars upload <host>`.
It SHALL print at most public keys, never the private key.

#### Scenario: Dry run
- **WHEN** the app runs with `--dry` and the key is missing or differs
- **THEN** it prints the same message and continues to `nh darwin switch --dry`

#### Scenario: Host without a machine key
- **WHEN** the hostname has no `sops/secrets/<host>-age.key/secret`, as for blackphos
- **THEN** the app skips the comparison and does not read `/var/lib/sops-nix/key.txt`

#### Scenario: Key file missing on a host with a machine key
- **WHEN** `just host darwin argentum` runs on argentum and `/var/lib/sops-nix/key.txt` does not exist
- **THEN** the app exits non-zero before `nh` runs and the message names `clan vars upload argentum`

#### Scenario: Matching key
- **WHEN** the public key of `/var/lib/sops-nix/key.txt` equals `sops/machines/<host>/key.json`
- **THEN** the app proceeds to `nh darwin switch`

#### Scenario: The earlier identity follows the recorded one
- **WHEN** `/var/lib/sops-nix/key.txt` holds the recorded post-quantum identity followed by one other identity
- **THEN** the app proceeds to `nh darwin switch`

#### Scenario: Another identity comes first
- **WHEN** `/var/lib/sops-nix/key.txt` holds another identity before the recorded one, holds three identities, or holds two while the recorded key is not post-quantum
- **THEN** the app exits non-zero before `nh` runs

## ADDED Requirements

### Requirement: `apply-public-halves` writes only the public halves its plan names

`apply-public-halves` SHALL read only public halves and sops metadata and SHALL change only recipient strings in `.sops.yaml`, the `key.json` files and the registry.
It SHALL write nothing unless its directory holds exactly the public halves its plan names, each stored private half has exactly its planned readers, each place holds the expected or the new recipient, and no file would keep a reader that is not post-quantum.

#### Scenario: A key-generation step stopped before storing the private half
- **WHEN** the directory holds a `<key>.new` file, or a stored private half still names a retired reader
- **THEN** the program exits non-zero naming the file and the tree is unchanged

#### Scenario: The program runs a second time
- **WHEN** the program runs again on the tree and the directory its first run left
- **THEN** it exits zero and no file changes

### Requirement: `reencrypt-all` replaces a file only after verifying it

`reencrypt-all` SHALL run one `sops rotate` per file of its table, on a copy beside the file, and SHALL replace the file only when the copy's readers are exactly the table's, its wrapped data key and every ciphertext differ from the file's, and every value kept its initialisation vector, type and length.
It SHALL skip a file whose readers are already the table's, and SHALL stop at the first file that fails, leaving that file as it was.

#### Scenario: A reader to remove is absent
- **WHEN** a file lacks a reader its table line removes
- **THEN** the program stops before running sops on it, naming the file and the reader

#### Scenario: A stopped run is resumed
- **WHEN** the program runs again after stopping part-way
- **THEN** the files already re-encrypted are skipped and their bytes do not change

#### Scenario: A scratch copy is left behind
- **WHEN** a `.<stem>.reencrypting<suffix>` copy of an interrupted run lies beside a file of the table
- **THEN** the program exits non-zero naming it, before it touches any file

### Requirement: `compare-reencrypted` opens every re-encrypted file with a reader that stays

`compare-reencrypted` SHALL decrypt every file of the table with the identity in `REENCRYPTION_RECOVERY_KEY` alone, which it never writes to a file, and SHALL compare each rotated file's decrypted bytes with those of its version at the parent commit, decrypted with the identity sops finds in its usual sources.
It SHALL print counts and file names only, and SHALL exit non-zero when any file differs or is not opened.

#### Scenario: An unencrypted value changed
- **WHEN** a rotated file's unencrypted value differs from its value at the parent commit
- **THEN** the program exits non-zero naming the file and prints neither value

#### Scenario: The identity is not a reader that stays
- **WHEN** the identity's public half is not among a file's readers afterwards in the table
- **THEN** the program exits 2 before it decrypts anything

### Requirement: `replace-keys-and-reencrypt` is one command for a whole re-encryption that resumes after any stop

`replace-keys-and-reencrypt` SHALL make the keys the plan stores, run `apply-public-halves`, `reencrypt-all` and the comparison in that order, and exit 0 only after the comparison passes.
It SHALL start only on the commit it is told to expect, read what is done from the tree and from a directory in the account's home, never make again a key whose private half is stored, ask for the recovery key only when the comparison starts, and change nothing outside the machine it runs on.

#### Scenario: A run ends after a private half is stored
- **WHEN** a run ends after a new key's stored file is written and before its public half has its final name
- **THEN** the next run gives that public half its final name and leaves the stored file as it is

#### Scenario: A run starts on a tree it cannot complete
- **WHEN** a public half of a key made elsewhere is missing, a scratch file is left, the commit under the working copy is not the one the program was told to expect, or that commit is not the prepared change
- **THEN** the program exits non-zero before it writes anything

#### Scenario: A key kept outside the repository has lost its private file
- **WHEN** such a key's public half has its final name and its private file is gone
- **THEN** the program exits non-zero before it writes anything

#### Scenario: The directory would be copied into a backup
- **WHEN** on macOS the directory that holds the private halves is not marked as left out of Time Machine
- **THEN** the program exits non-zero before it writes anything and names the command that makes and marks the directory

#### Scenario: A finished tree
- **WHEN** the program runs on a tree it has finished
- **THEN** no file changes and the comparison runs again
