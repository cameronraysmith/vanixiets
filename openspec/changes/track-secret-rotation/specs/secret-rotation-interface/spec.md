## ADDED Requirements

### Requirement: This capability states its own trust boundary

The machine SHALL guarantee only what it can observe from the repository's tree, its git history, the sops metadata of its encrypted files, the evaluated flake and the clock of the machine running the report.
It SHALL NOT claim that a value whose ciphertext changed was replaced at its issuer, that an issuer revoked an old value, that a copy outside the repository was replaced, or that the report is run.

#### Scenario: The boundary is read

- **WHEN** the trust boundary of `secret-rotation-interface` is read
- **THEN** it lists the observed inputs above and the four non-guarantees, and claims no end-to-end property

### Requirement: The registry declares places, classes, destroyed readers and one entry per secret

`flake.secretRotation` SHALL declare:
- `places.<place>` with a description, a URL and an account;
- `classes.<class>` with `intervalDays` (null for event-only classes), `triggers` and `sources`;
- `secrets.<id>` with `store`, `select`, `origin`, `place`, `procedure`, `class`, `overlap`, `mirrors` and `retired`;
- `destroyedReaders`, a list of the age public keys of former readers whose private halves the operator has recorded as destroyed.

#### Scenario: The registry is evaluated

- **WHEN** `flake.secretRotation` is evaluated
- **THEN** it has the four attributes above, every `secrets` entry has the nine fields, and `destroyedReaders` is `[ "age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy" ]`

### Requirement: Registry names are closed and ids follow the store

`place`, `class`, `procedure`, `store` and `origin` SHALL be enumerations, so that an undeclared name fails evaluation, and each `mirrors` element SHALL name another entry.
Ids SHALL be `vars:<generator>`, `sops:<name>`, `legacy:<file>#<key>` or `outside:<name>` by store; the report SHALL name a per-machine generator's instance on one host `vars:<generator>@<host>`.

#### Scenario: A misspelt place

- **WHEN** an entry sets `place = "cloudfare"`
- **THEN** evaluating the flake fails, naming the entry and the allowed places

#### Scenario: A mirror that names nothing

- **WHEN** `secrets."legacy:secrets/shared.yaml#FLAKE_UPDATER_PRIVATE_KEY".mirrors` names an id that is not declared
- **THEN** evaluating the flake fails, naming both ids

### Requirement: Hosts and readers are derived from the tree

For each `vars` entry, `resolved.hosts` SHALL be the hosts under `vars/per-machine/` that hold the generator, or, for a shared generator, the machines linked under its secret files' `machines/` directories; `resolved.readers` SHALL be the users and groups linked beside them.
No entry SHALL declare hosts.

#### Scenario: A shared generator deployed to nine hosts

- **WHEN** `vars/shared/ntfy-alerter/token/machines/` links argentum, cinnabar, electrum, galena, magnetite, pyrite, rosegold, scheelite and stibnite at trunk `0d7a12c3f3c0`
- **THEN** `resolved.hosts` of `vars:ntfy-alerter` is those nine machines

### Requirement: A fleet obligation fails a host whose generators lack an entry

The fleet obligation `secret-rotation-entries` SHALL report one problem per generator in `flake.lib.secretsBackend.generatorsOf hostConfig` with no `vars:<generator>` entry, and SHALL be registered in `checks/machines.nix`.
Its judge SHALL be one `flake.lib.mkJudgeCheck` check with a fixture host carrying an entry for every generator, which must report no problem, and a mutant with one generator removed from the registry, which must report exactly one.

#### Scenario: A new generator without an entry

- **WHEN** a module adds `vanixiets.secrets.example-token` on magnetite and no `vars:example-token` entry exists
- **THEN** `nixos-magnetite` fails, naming `example-token`

### Requirement: A structural check ties every encrypted item in the tree to an entry

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each of the following:
- every directory `vars/{per-machine/*,shared}/<generator>` whose generator has no entry;
- every `sops/secrets/<name>` with no entry;
- every top-level key of a flat legacy YAML file with no entry;
- every file under `secrets/clusters/` or `secrets/bridge/` with no file-level entry;
- every entry whose `select` names nothing in the tree.

#### Scenario: A key added to a home secret file

- **WHEN** a key `new-api-key` is added to `secrets/home-manager/users/crs58/secrets.yaml` without an entry
- **THEN** the check fails, naming `legacy:secrets/home-manager/users/crs58/secrets.yaml#new-api-key`

#### Scenario: A retired generator directory

- **WHEN** `vars/per-machine/gcp-vm/tor_tor` exists and its entry sets `retired = true`
- **THEN** the check reports no problem for it

### Requirement: The structural check evaluates without builds and carries mutants

The check SHALL read legacy keys by matching `^<key>: ENC[` in `builtins.readFile`, SHALL import no derivation during evaluation, SHALL carry a `testSizes.checks` entry, and SHALL carry two mutants, a phantom generator directory without an entry and an entry naming a missing file, each of which must yield exactly one problem.

#### Scenario: The mutants are judged

- **WHEN** the check is built
- **THEN** each mutant yields exactly one problem and the real tree yields none

### Requirement: The report dates a key pair by its public half

For a key pair whose public half is committed, `nix run .#secret-rotation-report`, run in a checkout with git history, SHALL take the value's last change as the author date of the last commit that changed the public half.

#### Scenario: A host key is regenerated

- **WHEN** a commit changes `vars/per-machine/magnetite/openssh/ssh.id_ed25519.pub/value`
- **THEN** the last change of `vars:openssh@magnetite` is that commit's author date

### Requirement: The report dates a value by the earliest revision carrying its ciphertext

Otherwise the report SHALL take the sops `lastmodified` of the earliest revision, following renames, whose `ENC[…,data:…]` ciphertext of the value equals the current one, skipping a revision that changed the file's recipients and re-encrypted every value of a file holding more than one; for a generator it SHALL take the oldest date of its secret files.

#### Scenario: A rename

- **WHEN** the report derives `vars:zerotier-identity-electrum`, whose files were moved on 2026-05-29 and 2026-06-07
- **THEN** its last change predates both moves

#### Scenario: A narrowing with a data-key renewal

- **WHEN** the report derives `legacy:secrets/shared.yaml#GITHUB_TOKEN` at trunk `0d7a12c3f3c0`
- **THEN** its last change is 2025-09-10, not 2026-11-16, the date of `74f6d1685`, which changed the recipients and every value's ciphertext together

#### Scenario: A file imported with an older lastmodified

- **WHEN** the report derives `vars:emergency-access@cinnabar`, whose first commit is 2025-11-24
- **THEN** its last change is the file's recorded `lastmodified`, 2025-11-13

#### Scenario: One key deleted from a multi-key file

- **WHEN** the report derives `legacy:secrets/home-manager/users/crs58/secrets.yaml#github-token` after `59a18bd3c` deleted another key in that file
- **THEN** its last change is unchanged by that commit

### Requirement: The report reads only public data and names its evidence

The report SHALL decrypt nothing, SHALL name the commit each date comes from, SHALL take a GitHub Actions secret's date from `updatedAt` in `gh secret list`, and without git history SHALL fall back to the file's current `lastmodified` and say so.

#### Scenario: No git history

- **WHEN** the report runs on a copy of the tree without `.git`
- **THEN** every date it prints is the file's `lastmodified`, and its output states that the dates are file-level

### Requirement: The report lists removed readers of live values

For each value, the report SHALL compute the recipients of every revision since its current ciphertext appeared, minus the current recipients, and list the value as due unless every one of them is in `destroyedReaders`, naming each from today's `.sops.yaml`, `sops/users` or `sops/machines`, else from the `.sops.yaml` anchor that named it in history, else by its public key.

#### Scenario: A value held by a removed reader that is not destroyed

- **WHEN** the report runs at trunk `0d7a12c3f3c0`
- **THEN** `legacy:secrets/shared.yaml#FAST_FORWARD_PAT` is due, naming among others `&blackphos` and the keys of raquel, janettesmith and christophersmith

#### Scenario: A value held only by the destroyed development key

- **WHEN** the report runs at trunk `0d7a12c3f3c0`, where the retired `&dev` key `age1js028x…` is the only removed reader of `legacy:secrets/home-manager/users/crs58/secrets.yaml#github-token`
- **THEN** that value is not due on account of removed readers, and no value is listed with `&dev` among its reasons

### Requirement: The report groups due entries into batches by place

The report SHALL print, for a given date (today by default), every entry that is due or overdue, grouped by `place`, the `clan` place further grouped by the union of `resolved.hosts`, with every `mirrors` entry pulled into the batch of the entry it mirrors.

#### Scenario: A mirrored copy

- **WHEN** `legacy:secrets/shared.yaml#FLAKE_UPDATER_PRIVATE_KEY` is due and mirrors `vars:vanixiets-effects-secrets`
- **THEN** both appear in the same batch

### Requirement: The report orders each batch and prints its steps

Within a batch the report SHALL put `overlap = true` entries before `overlap = false` ones and a generator before the generators that depend on it, SHALL print each entry's `procedure` step template filled from the entry, and SHALL end each batch with one `clan machines update` per host set; with `--json` it SHALL print the same content as JSON.

#### Scenario: Two magnetite generators due

- **WHEN** `vars:greptimedb-users@magnetite` and `vars:perses-encryption-key@magnetite` are due on the same date
- **THEN** one batch for host set `magnetite` lists both `clan vars generate magnetite --regenerate --generator …` steps and one `clan machines update magnetite`

#### Scenario: A certificate authority and its certificates

- **WHEN** `vars:otel-ca` is due
- **THEN** its batch lists `vars:otel-ca` before every `vars:otel-cert@<host>`, and the CA step adds the new certificate beside the old one before the certificates are regenerated

### Requirement: No scheduled effect reads the registry

No systemd timer, launchd agent, nixbot effect or CI step SHALL run the report or read `flake.secretRotation`, until a change names the fact such a run establishes that the report run by the operator does not.

#### Scenario: The effect outputs are listed

- **WHEN** the flake's `effects`, `herculesCI` outputs and every host's timers are read after this change
- **THEN** none of them names `secret-rotation-report`
