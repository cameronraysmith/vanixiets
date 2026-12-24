## ADDED Requirements

### Requirement: This capability states its own trust boundary

The machine SHALL guarantee only what it can observe from the repository's tree, its git history, the sops metadata of its encrypted files, the evaluated flake and the clock of the machine running the report.
It SHALL NOT claim any of the six non-guarantees below.

**Non-guarantees**: that a value whose ciphertext changed was replaced at its issuer; that an issuer revoked an old value; that a copy outside the repository was replaced; that the report is run; that a reader key's private half lives only where its recorded `custody` says; and that a post-quantum reader resists a quantum computer.

#### Scenario: The boundary is read

- **WHEN** the trust boundary of `secret-rotation-interface` is read
- **THEN** it lists the observed inputs above and the six non-guarantees, and claims no end-to-end property

### Requirement: The registry declares places, classes, destroyed readers and one entry per secret

`flake.secretRotation` SHALL declare:
- `places.<place>` with a description, a URL and an account;
- `classes.<class>` with `intervalDays` (null for event-only classes), `triggers`, `sources` and `risk`;
- `secrets.<id>` with `store`, `select`, `origin`, `place`, `procedure`, `class`, `overlap`, `ends`, `mirrors`, `retired`, `risk` and `unlocks`;
- `destroyedReaders`, the age public keys of former readers whose private halves the operator recorded as destroyed.

#### Scenario: The registry is evaluated

- **WHEN** `flake.secretRotation` is evaluated
- **THEN** it has the attributes above, every `secrets` entry has the twelve fields, and `destroyedReaders` is `[ "age1js028xag70wpwpp47elpq50mjjv7zn7sxuwuhk8yltkjzqzdvq5qq8w8cy" ]`

### Requirement: The registry declares reader keys and dated batches

`flake.secretRotation` SHALL declare `readerKeys.<name>` with `recipient`, `type`, `custody`, `holder` and `roles`, and `datedBatches.<name>` with `date` (null until set), `description`, `sources`, `retiresReaderTypes`, `reencryptions` and `enforced`.
An entry's `risk` SHALL default to null, meaning its class's `risk`, and its `unlocks` to the empty list.

**Sources**: each `sources` element, of a class or a dated batch, is a reference's title and URL.

#### Scenario: The dated batches are evaluated

- **WHEN** `flake.secretRotation.datedBatches` is evaluated before the batch's re-encryption lands
- **THEN** it has exactly `post-quantum-readers`, with `retiresReaderTypes = [ "x25519" "x25519-from-ssh" ]`, `date = null`, `reencryptions = [ ]` and `enforced = false`

### Requirement: Classes and reader keys carry descriptions and an expiry lead

Each `classes.<class>` SHALL declare a `description` and MAY declare `expiryLeadDays`, a positive number of days, null by default; a value of a class with `expiryLeadDays` SHALL be due that many days before its certificate expires, when that comes before its interval.
Each `readerKeys.<name>` MAY declare a `description`, null by default.

#### Scenario: The certificate classes are evaluated

- **WHEN** `flake.secretRotation.classes` is evaluated
- **THEN** `ca-key` has `intervalDays = 1095` and `expiryLeadDays = 180`, and `leaf-cert` has `intervalDays = null` and `expiryLeadDays = 30`

### Requirement: A reader key names its clan users and may declare its files

Each `readerKeys.<name>` MAY declare `clanUsers`, the clan users whose `sops/users/<u>/key.json` lists its recipient, and `reads`, the repository-relative paths of the only encrypted files that may name its recipient.
`clanUsers` SHALL default to the empty list and `reads` to null, which leaves the key's reach to the rules and groups that name it.

#### Scenario: The operator key's clan users are evaluated

- **WHEN** `flake.secretRotation.readerKeys.admin-user` is evaluated
- **THEN** its `clanUsers` is `[ "cameron" "crs58" ]` and its `reads` is null

### Requirement: Identifiers and fixtures are never replaced

Each `classes.<class>` MAY declare `neverReplaced`, false by default, and exactly `identifier` and `fixture` SHALL set it.
A value of class `fixture` protects nothing and is entered so that every encrypted value has an entry; the report SHALL never list it as due, as a problem, or as a value a reader exposes.

#### Scenario: The never-replaced classes are evaluated

- **WHEN** `flake.secretRotation.classes` is evaluated
- **THEN** `identifier` and `fixture` have `neverReplaced = true` and every other class has `neverReplaced = false`

### Requirement: Registry names are closed and ids follow the store

`place`, `class`, `procedure`, `store` and `origin` SHALL be enumerations, so that an undeclared name fails evaluation, and each `mirrors` element SHALL name another entry.
Ids SHALL be `vars:<generator>` or `vars:<generator>/<file>`, `sops:<name>`, `legacy:<file>#<key>` or `outside:<name>` by store, and `select` SHALL be the id after its prefix except for `outside`; the report SHALL name a per-machine generator's instance on one host `vars:<generator>@<host>`.

#### Scenario: A misspelt place

- **WHEN** an entry sets `place = "cloudfare"`
- **THEN** evaluating the flake fails, naming the entry and the allowed places

#### Scenario: A mirror that names nothing

- **WHEN** `secrets."legacy:secrets/shared.yaml#FLAKE_UPDATER_PRIVATE_KEY".mirrors` names an id that is not declared
- **THEN** evaluating the flake fails, naming both ids

### Requirement: A legacy key is a path through the file

In `legacy:<file>#<key>`, `<key>` SHALL be the path from the file's top level to an encrypted value, mapping keys and list indices joined by `/`; an entry SHALL cover every encrypted leaf at or below its path, so a mapping whose own keys contain `/` is entered whole, and only when its leaves are identifiers or one value together.

#### Scenario: A value inside a list

- **WHEN** `legacy:secrets/clusters/local/argocd-repo-credentials.enc.yaml#spec/secretTemplates/0/stringData/password` is declared
- **THEN** it names the `password` under `stringData` of the first element of `spec.secretTemplates`, and covers no other leaf

### Requirement: A generator is entered whole or file by file

A generator SHALL have either one `vars:<generator>` entry or `vars:<generator>/<file>` entries for its files, never both; evaluating the flake SHALL fail, naming both ids, when it has both.

#### Scenario: A bundle entered both ways

- **WHEN** `vars:vanixiets-effects-secrets` and `vars:vanixiets-effects-secrets/secrets` are both declared
- **THEN** evaluating the flake fails, naming both ids

### Requirement: A secret's place may be unrecorded

`place = "unrecorded"` SHALL mean that where the value is issued has not been established, never that it has no issuer; no `places` record SHALL be named `unrecorded`, so that evaluating the flake fails, naming it, when one is.

#### Scenario: A place record takes the reserved name

- **WHEN** `flake.secretRotation.places.unrecorded` is declared
- **THEN** evaluating the flake fails, naming `places.unrecorded`

### Requirement: Only a value never replaced may have no place

An entry whose class sets `neverReplaced` MAY have `place = null`, and an identifier MAY still name the place that issued it; every other entry SHALL name a declared place or `unrecorded`, and evaluating the flake SHALL fail, naming the entry, when it has none.

#### Scenario: A token without a place

- **WHEN** `secrets."sops:hetzner-api-token"` sets `place = null`
- **THEN** evaluating the flake fails, naming `sops:hetzner-api-token`

#### Scenario: A fixture without a place

- **WHEN** `secrets."legacy:secrets/test.yaml#test_key"` has class `fixture` and no place
- **THEN** the flake evaluates

### Requirement: Procedure and overlap claim only what is established

An entry whose class sets `neverReplaced` SHALL have `procedure = null` and every other entry SHALL have a procedure; evaluating the flake SHALL fail, naming the entry, on either mismatch.
`procedure = "unrecorded"` SHALL mean that the procedure for replacing the value has not been established; it names no steps.
`overlap = true` SHALL mean it is established that the issuer holds the old and the new value live at once; `overlap = false` SHALL assert nothing and is the safe reading.

#### Scenario: A misspelt procedure

- **WHEN** an entry sets `procedure = "regnerate"`
- **THEN** evaluating the flake fails, naming the entry and the allowed procedures

#### Scenario: An identifier with a procedure

- **WHEN** `secrets."vars:state-version"` sets `procedure = "regenerate"`
- **THEN** evaluating the flake fails, naming `vars:state-version`

#### Scenario: A secret without a procedure

- **WHEN** `secrets."sops:hetzner-api-token"` sets `procedure = null`
- **THEN** evaluating the flake fails, naming `sops:hetzner-api-token`

### Requirement: An issued value states when its issuer ends it

An entry's `ends` SHALL be the UTC date on which the issuer ends the value, a day of the calendar written `YYYY-MM-DD`, or `never` for a value the issuer ends at no date, or `unknown` where the date has not been established; it SHALL default to null, which states nothing.
Evaluating the flake SHALL fail, naming the entry, when an entry of origin `issued` whose class has the trigger `issuer-expiry` has neither `ends` nor a `probe`, which reads the end of a grant that each sign-in moves.
The report SHALL list a value as due from the date in `ends`, and SHALL ask for each `unknown` one.

#### Scenario: A token without an end

- **WHEN** an entry of origin `issued` and class `forge-token` sets no `ends`
- **THEN** evaluating the flake fails, naming the entry and what `ends` takes

#### Scenario: A date the calendar does not have

- **WHEN** an entry sets `ends = "2027-02-29"`
- **THEN** evaluating the flake fails, naming the entry

### Requirement: The end of an issued value reaches a person before it comes

The fleet-alert rules `SecretValueEndsSoon` and `SecretValueEnded`, both at `warning` with a `for` of 0, SHALL each return one instance per entry that has a date in `ends` and is not `retired`, labelled `secret` and `ends`: the first from 14 days before the date on, the second from the start of the date on.
They SHALL be rendered, as constants, from each entry's id, `retired` and `ends` and from nothing else of it, so that no host reads the registry at run time and no request carries a value; each SHALL return nothing while no entry has a date.

**A date counts once deployed**: a date recorded in `ends` takes effect only when magnetite is deployed with it, so after a replacement `SecretValueEndsSoon`, and `SecretValueEnded` once the old date has come, go on until the new date is deployed.

#### Scenario: Dates around the two weeks

- **WHEN** the rules are evaluated over entries ending 13, 14 and 15 days ahead and one whose date has passed
- **THEN** `SecretValueEndsSoon` returns all but the one 15 days ahead, and `SecretValueEnded` only the one whose date has passed

### Requirement: Reader-key and risk names are closed

A reader key's `type` SHALL be one of `x25519`, `x25519-from-ssh`, `mlkem768-x25519` and `mlkem768-p256-tag`; its `custody` a non-empty list drawn from `file`, `password-manager`, `hardware` and `offline`, or `[ "unrecorded" ]`; its `roles` a non-empty list drawn from `root`, `home`, `machine`, `deployer`, `ci` and `recovery`; `risk` one of `outside`, `trust`, `inside`, `data`, `accepted` and `none`; and each `unlocks` element SHALL name a `readerKeys` entry.

#### Scenario: A misspelt custody

- **WHEN** a reader key sets `custody = [ "yubikey" ]`
- **THEN** evaluating the flake fails, naming the reader key and the allowed values

### Requirement: A reader key's custody may be unrecorded

`custody = [ "unrecorded" ]` SHALL mean that where the key's private half is kept has not been established, never that it is held nowhere; `unrecorded` SHALL appear only alone, so that evaluating the flake fails, naming the reader key, when it appears beside another value.

#### Scenario: Unrecorded beside a place

- **WHEN** a reader key sets `custody = [ "unrecorded" "file" ]`
- **THEN** evaluating the flake fails, naming the reader key

### Requirement: Hosts and readers are derived from the tree

For each `vars` entry, `resolved.hosts` SHALL be the hosts under `vars/per-machine/` that hold the generator, or, for a shared generator, the machines linked under its secret files' `machines/` directories; `resolved.readers` SHALL be the users and groups linked beside them. For a `vars:<generator>/<file>` entry both SHALL be read from that file alone.
No entry SHALL declare hosts.

#### Scenario: A shared generator deployed to nine hosts

- **WHEN** `vars/shared/ntfy-alerter/token/machines/` links argentum, cinnabar, electrum, galena, magnetite, pyrite, rosegold, scheelite and stibnite at trunk `0d7a12c3f3c0`
- **THEN** `resolved.hosts` of `vars:ntfy-alerter` is those nine machines

### Requirement: A fleet obligation fails a host whose generators lack an entry

The fleet obligation `secret-rotation-entries` SHALL report one problem per generator in `flake.lib.secretsBackend.generatorsOf hostConfig` with neither a `vars:<generator>` entry nor a `vars:<generator>/<file>` entry, and SHALL be registered in `checks/machines.nix`.
Its judge SHALL be one `flake.lib.mkJudgeCheck` check whose accepting fixture reports no problem and whose mutant, one generator without an entry, reports exactly one.

#### Scenario: A new generator without an entry

- **WHEN** a module adds `vanixiets.secrets.example-token` on magnetite and no `vars:example-token` entry exists
- **THEN** `nixos-magnetite` fails, naming `example-token`

### Requirement: A structural check ties every encrypted item in the tree to an entry

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each of the following:
- every `vars/{per-machine/*,shared}/<generator>` with no entry;
- for a generator entered file by file, every file directory holding a `secret` with no `vars:<generator>/<file>` entry;
- every `sops/secrets/<name>` with no entry;
- every encrypted leaf of a file under `secrets/` that no entry covers at or above its key path.

#### Scenario: A key added to a home secret file

- **WHEN** a key `new-api-key` is added to `secrets/home-manager/users/crs58/secrets.yaml` without an entry
- **THEN** the check fails, naming `legacy:secrets/home-manager/users/crs58/secrets.yaml#new-api-key`

#### Scenario: A retired generator directory

- **WHEN** `vars/per-machine/gcp-vm/tor_tor` exists and its entry sets `retired = true`
- **THEN** the check reports no problem for it

### Requirement: A structural check ties every entry to something in the tree

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each `vars:`, `sops:` or `legacy:` entry that names no directory, file directory or encrypted leaf in the tree.

#### Scenario: A list element inserted before an indexed one

- **WHEN** an element is inserted at the start of `spec.secretTemplates` in `secrets/clusters/local/argocd-repo-credentials.enc.yaml`
- **THEN** the check fails, naming each `…#spec/secretTemplates/0/…` entry that no longer names a leaf and each leaf now at index 1 that no entry covers

### Requirement: The structural check holds the registry's relations

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each `mirrors` element naming no entry or an entry that does not mirror back, each `unlocks` element naming no `readerKeys` entry, and each `readerKeys` entry that no entry unlocks.

#### Scenario: A one-way mirror

- **WHEN** `secrets."sops:cloudflare-api-token".mirrors` names an entry whose `mirrors` does not name it back
- **THEN** the check fails, naming both ids

### Requirement: The structural check ties every reader key in the tree to an entry

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each of the following:
- every recipient in `.sops.yaml`, `sops/users/*/key.json` or `sops/machines/*/key.json` without exactly one `readerKeys` entry;
- every `readerKeys` entry whose `recipient` the tree does not name;
- every `readerKeys` entry whose `type` disagrees with its recipient's prefix (next requirement);
- while a dated batch has `enforced = true`, every recipient so named whose type that batch retires.

**Reason**: `AGE_PQC_REQUIRED` stops only the age command-line tool and not sops from encrypting to a classical reader (A689), so the `enforced` rule here is the only control that keeps a classical reader out of a sops file.

#### Scenario: A post-quantum recipient typed as classical

- **WHEN** `readerKeys.cinnabar` has an `age1pq1…` recipient and `type = "x25519"`
- **THEN** the check fails, naming `cinnabar`

#### Scenario: The post-quantum batch is enforced with a classical anchor left

- **WHEN** `datedBatches.post-quantum-readers.enforced` is true and `.sops.yaml` still names the classical `&admin` key
- **THEN** the check fails, naming `admin`

### Requirement: A reader key's type agrees with its recipient's prefix

A `readerKeys` entry's `type` SHALL count as agreeing with its recipient's prefix only when `mlkem768-x25519` has `age1pq1`, `mlkem768-p256-tag` has `age1tagpq1`, and a classical type has neither.

#### Scenario: A tagged recipient typed as a native hybrid

- **WHEN** `readerKeys.k3d-local` has an `age1tagpq1…` recipient and `type = "mlkem768-x25519"`
- **THEN** `secret-rotation-registry` fails, naming `k3d-local`

### Requirement: The structural check keeps key material post-quantum and the recovery key complete

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each of the following:
- every file of an entry whose `unlocks` names a post-quantum reader key, when that file has a recipient of a classical type;
- every encrypted file under `secrets/`, `sops/secrets/` or `vars/` that a post-quantum reader key with the `recovery` role does not read.

**Reason**: the fleet's clan generates post-quantum machine keys through the override `pkgs/by-name/clan-cli`, held by `checks.x86_64-linux.clan-cli-age`, and stores each private half to the readers it already has, so a post-quantum key can be stored to a classical reader by clan itself.

#### Scenario: A new machine key stored with a classical reader

- **WHEN** `sops/secrets/cinnabar-age.key/secret` holds a post-quantum machine key and lists the classical `fleet-deployers` member among its recipients
- **THEN** the check fails, naming `sops:cinnabar-age.key`

#### Scenario: The recovery key misses clan's tree

- **WHEN** a post-quantum reader key with the `recovery` role reads every legacy file but no file under `vars/`
- **THEN** the check fails, naming each `vars/` file it does not read

### Requirement: The structural check keeps clan's age plugin list empty

`checks.x86_64-linux.secret-rotation-registry` SHALL report one problem for each plugin that `clan.secrets.age.plugins` names.

**Reason**: clan puts a named plugin from its own nixpkgs ahead of the caller's `PATH` and passes no flake-reference plugin to sops (A690), so naming `age-plugin-yubikey` would hide the person's 0.6.0 behind clan's 0.5.1, which has no post-quantum mode.

#### Scenario: A plugin is named for clan

- **WHEN** `clan.secrets.age.plugins` is `[ "age-plugin-yubikey" ]`
- **THEN** the check fails, naming `age-plugin-yubikey`

### Requirement: The structural check reads the tree without import-from-derivation and carries mutants

The check SHALL read directory names at evaluation with `builtins.readDir`, SHALL parse the files under `secrets/` at build time inside its own derivation with the registry's legacy ids passed in as data, SHALL import no derivation and read no derivation's output during evaluation, SHALL carry a `testSizes.checks` entry, and SHALL carry a mutant for each rule it holds and for each refusal of the registry's options.

#### Scenario: The mutants are judged

- **WHEN** the check is evaluated and built
- **THEN** each mutant yields the problems it expects, a mutant of a rule the registry implements itself yielding that rule's exact problem; the live registry and tree yield none; and a case that does not names itself and what it expected

### Requirement: The structural check fails on every problem it reports

`checks.x86_64-linux.secret-rotation-registry` SHALL fail whenever it reports a problem, and SHALL report every problem it finds in one run, the findings of evaluation and of the legacy parse together in its build log, rather than stopping at the first.

#### Scenario: Two problems at once

- **WHEN** a generator directory without an entry and a legacy key without an entry are added in one commit
- **THEN** the check's build fails, and its log names both

### Requirement: The report dates a key pair by its public half

For a key pair whose public half is committed, `nix run .#secret-rotation-report`, run in a checkout with git history, SHALL take the value's last change as the author date of the last commit that changed the public half.

#### Scenario: A host key is regenerated

- **WHEN** a commit changes `vars/per-machine/magnetite/openssh/ssh.id_ed25519.pub/value`
- **THEN** the last change of `vars:openssh@magnetite` is that commit's author date

### Requirement: The report dates a value by the earliest revision carrying its ciphertext

Otherwise the report SHALL take the sops `lastmodified` of the earliest revision, following renames, whose `ENC[…,data:…]` ciphertext of the value equals the current one, skipping a revision that re-encrypted every value of a file holding more than one, whatever its recipients, because a data-key renewal changes no value; it SHALL mark a date read from a changed value of a single-value file as possibly only re-encrypted; for a generator it SHALL take the oldest date of its secret files.

#### Scenario: A rename

- **WHEN** the report derives `vars:zerotier-identity-electrum`, whose files were moved on 2026-05-29 and 2026-06-07
- **THEN** its last change predates both moves

#### Scenario: A bare data-key renewal of a multi-value file

- **WHEN** a commit runs `sops rotate` alone on a file holding several values
- **THEN** no value of that file takes that commit's date

#### Scenario: A changed single-value file

- **WHEN** a commit changes the ciphertext of the one value of a file
- **THEN** the value takes that commit's `lastmodified`, marked "replaced or only re-encrypted, not distinguishable from history"

#### Scenario: A narrowing with a data-key renewal

- **WHEN** the report derives `legacy:secrets/shared.yaml#GITHUB_TOKEN` at trunk `0d7a12c3f3c0`
- **THEN** its last change is 2025-09-10, not 2026-11-16, the date of `74f6d1685`, which changed the recipients and every value's ciphertext together

#### Scenario: A file imported with an older lastmodified

- **WHEN** the report derives `vars:emergency-access@cinnabar`, whose first commit is 2025-11-24
- **THEN** its last change is the file's recorded `lastmodified`, 2025-11-13

#### Scenario: One key deleted from a multi-key file

- **WHEN** the report derives `legacy:secrets/home-manager/users/crs58/secrets.yaml#github-token` after `59a18bd3c` deleted another key in that file
- **THEN** its last change is unchanged by that commit

### Requirement: Only a declared re-encryption is not a rotation

For a file of any size, the report SHALL also skip a revision listed in a dated batch's `reencryptions` that changed every value's ciphertext in the file and after which the file has no recipient of a type that batch retires, continuing the walk as if the ciphertext had not changed; it SHALL skip no other revision on that account.

#### Scenario: A single-value var re-encrypted to post-quantum readers

- **WHEN** a commit listed in `datedBatches.post-quantum-readers.reencryptions` removes every classical recipient from `vars/shared/ntfy-alerter/token/secret` and renews its data key
- **THEN** the token's last change is the date it had before that commit

#### Scenario: A classical reader left behind

- **WHEN** a listed commit removes the last `x25519-from-ssh` recipient from a single-value file and renews its data key while the `x25519` `&admin` still reads it
- **THEN** the commit is a rotation for that value, and its removed recipients make it due

#### Scenario: An unlisted re-encryption

- **WHEN** a commit that is not listed removes every classical recipient from a single-value file and renews its data key
- **THEN** the commit is a rotation for that value

### Requirement: The report warns of a re-encryption split in two

The report SHALL warn, naming both commits and the file, when a commit that changed every value's ciphertext and no recipient of a file follows a commit that only removed recipients of a retired type from it.

#### Scenario: updatekeys and rotate committed apart

- **WHEN** one commit runs `sops updatekeys` removing the classical recipients of a file and the next runs `sops rotate` on it
- **THEN** the report warns that the pair would give a false `replaced`, naming both commits

### Requirement: The report reads only public data and names its evidence

The report SHALL decrypt nothing, SHALL name the commit each date comes from, SHALL take a GitHub Actions secret's date from `updatedAt` in `gh secret list` only with `--github` and otherwise list it as of unknown date, and without git history SHALL fall back to the file's current `lastmodified` and say so.

#### Scenario: No git history

- **WHEN** the report runs on a copy of the tree without `.git`
- **THEN** every date it prints is the file's `lastmodified`, and its output states that the dates are file-level

### Requirement: The report lists removed readers of live values

For each value, the report SHALL compute the recipients of every revision since its current ciphertext appeared, minus the current recipients, and list the value as due unless every one of them is in `destroyedReaders` or is a recipient of a retired type removed by a revision that `Only a declared re-encryption is not a rotation` skips, naming each from today's `.sops.yaml`, `sops/users` or `sops/machines`, else from the `.sops.yaml` anchor that named it in history, else by its public key.

#### Scenario: A value held by a removed reader that is not destroyed

- **WHEN** the report runs at trunk `0d7a12c3f3c0`
- **THEN** `legacy:secrets/shared.yaml#FAST_FORWARD_PAT` is due, naming among others `&blackphos` and the keys of raquel, janettesmith and christophersmith

#### Scenario: A value held only by the destroyed development key

- **WHEN** the report runs at trunk `0d7a12c3f3c0`, where the retired `&dev` key `age1js028x…` is the only removed reader of `legacy:secrets/home-manager/users/crs58/secrets.yaml#github-token`
- **THEN** that value is not due on account of removed readers, and no value is listed with `&dev` among its reasons

### Requirement: A value due through a removed reader is due now

When a value is due because of removed readers and not by a date, the report SHALL print its due date as now and name, for each removed reader, the commit and date at which it left the file, because the date of the run changes with every run and says nothing about the value.

#### Scenario: A removed reader and no date passed

- **WHEN** a reader is removed from a file in one commit and the value's interval has not passed
- **THEN** the value is listed as due now, naming that reader with the commit and its date

### Requirement: The report types every reader

The report SHALL take each recipient's type from its `readerKeys` entry, or for a recipient with none from its prefix: `age1pq1` as `mlkem768-x25519`, `age1tagpq1` as `mlkem768-p256-tag`, any other as `x25519`.

#### Scenario: A removed reader with no entry

- **WHEN** the report meets the retired `&orb-nixos` recipient in history, which has no `readerKeys` entry
- **THEN** it types that recipient `x25519`

### Requirement: The report reports a dated batch's progress

With `--batch <name>` the report SHALL classify every live value as `still-classical`, `re-encrypted`, `replaced`, `accepted`, `not-secret` or `no-ciphertext`, and SHALL print the count of each, the values of the first three grouped by effective `risk` (`outside`, `trust`, `inside`, `data`) and then by `place`, and every file with a current recipient of a retired type, naming those recipients.
`destroyedReaders` SHALL NOT change this classification.

**Classes**: a value is `still-classical` when a current recipient of its file has a type the batch retires; `re-encrypted` when none does but a revision from the value's last change onward had one; `replaced` when no such revision exists; `accepted` when its effective `risk` is `accepted`; `not-secret` when it is `none`; and `no-ciphertext` when it is an `outside` entry with no `mirrors` entry in the repository, while an `outside` entry with one takes that mirror's class.

#### Scenario: Before any post-quantum reader exists

- **WHEN** the report runs with `--batch post-quantum-readers` at trunk `0d7a12c3f3c0`
- **THEN** every live value with repository ciphertext whose effective `risk` is neither `accepted` nor `none` is `still-classical`, and the counts of `re-encrypted` and `replaced` are 0

#### Scenario: A value held only by the destroyed development key

- **WHEN** the report runs with `--batch post-quantum-readers` and `&dev` was a recipient of `legacy:secrets/home-manager/users/crs58/secrets.yaml#github-token` when its current value was written
- **THEN** that value is not `replaced`, though `&dev` is in `destroyedReaders`

#### Scenario: A mixed file

- **WHEN** a file has one `age1pq1…` recipient and one classical recipient
- **THEN** every value in it is `still-classical`, and the file is listed with the classical recipient

### Requirement: A dated batch's date makes its unfinished values due

When a dated batch's `date` is set and not after the report's date, every value that is `still-classical` or `re-encrypted` SHALL be due, naming the batch, and SHALL join the batch of its `place`; while `date` is null, no value SHALL be due on the batch's account.

#### Scenario: The date has passed

- **WHEN** `datedBatches.post-quantum-readers.date` is before the `--as-of` date and a value is `re-encrypted`
- **THEN** the value is listed as due with `post-quantum-readers` as its reason, in the batch of its place

### Requirement: The report lists what one stolen key opens

With `--custody` the report SHALL list, for each `readerKeys` entry whose `custody` includes `file` or `password-manager`, every entry whose secret files list that key as a current recipient, and, transitively, every entry readable by a key named in the `unlocks` of an entry already listed; it SHALL state that custody is as declared.

#### Scenario: The operator key and the machine keys

- **WHEN** the report runs with `--custody`, `readerKeys.admin-user.custody` includes `file`, and `sops:magnetite-age.key` lists `admin-user` as a reader and unlocks `readerKeys.magnetite`
- **THEN** the listing for `admin-user` includes every entry whose files list `magnetite` as a reader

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

No systemd timer, launchd agent, nixbot effect or CI step SHALL run the report, and nothing but a flake check SHALL read `flake.secretRotation`, until a change names the fact such a run establishes that the report run by the operator does not.

**The fleet alert rules**: `SecretValueEndsSoon` and `SecretValueEnded` are rendered from each entry's id, `retired` and `ends` and from nothing else of it; the evaluator that runs them reads no registry. The fact they establish is that a value's issuer is about to end it, or has ended it, on a day when nobody runs the report.

**Flake checks**: the registry check and the fleet obligation read the registry on every pull request the build service evaluates, including the `enforced` rule, but read neither the clock nor history, so they establish nothing about due-ness and are not scheduled effects.

#### Scenario: The effect outputs are listed

- **WHEN** the flake's `effects`, `herculesCI` outputs and every host's timers are read after this change
- **THEN** none of them names `secret-rotation-report`
