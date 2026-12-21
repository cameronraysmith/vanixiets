## ADDED Requirements

### Requirement: The undeclared-login rule judges rows by their receive time against the declared set

`SshLoginWithUndeclaredKey` SHALL be an SQL rule on `devloop`, severity `critical`, `for = "0s"`, with one instance per host, account, key type, fingerprint and method among the `login_event` rows whose `received_at` is within the last 12 hours and whose method is not `publickey` or whose host, account and fingerprint are not in the declared set, tested with `NOT EXISTS` so that a row with a null account or fingerprint fires, and excluding account `gitea` on host `magnetite`.

**Discharged by**: `vmTests.x86_64-linux.alert-rule-sql`, over fixture rows with one mutant per condition, among them a row whose `ts` is three days old and whose `received_at` is now and a `publickey` row with a null fingerprint; `checks.x86_64-linux.fleet-alert`'s replay; and the rule half of `fleet-ingress`'s `loginRecord`.

#### Scenario: A mutant windows on the login time

- **WHEN** the rule is rendered windowing on `ts` and run over the fixture
- **THEN** its answer differs from the required one in the row whose `ts` is three days old

### Requirement: The login-silence rule compares each collecting NixOS host's metrics with its login rows

A warning rule SHALL return one instance per collecting NixOS host that has a `fleet` memory series in the last 24 hours and no `login_event` row received in the last 24 hours.

**Discharged by**: `vmTests.x86_64-linux.alert-rule-sql` over fixture rows, with a mutant.

#### Scenario: A host with metrics and no logins

- **WHEN** the fixture holds a host's memory series and no login row for it in 24 hours
- **THEN** the rule returns that host and no other

### Requirement: The declared login keys are rendered from the registries alone

`flake.lib.loginEnvelope` SHALL list, from the registries alone and without evaluating a host, every collecting NixOS host's accounts and authorized key lines.

**Discharged by**: `checks.x86_64-linux.login-envelope`, with a mutant that drops a line.

#### Scenario: A registry line is dropped

- **WHEN** the check runs over the set with one line dropped
- **THEN** it fails, naming the host and account that lost it

### Requirement: Each machine check binds the declared login keys to its host

A fleet obligation in each machine check SHALL require the host's evaluated authorized keys to equal `flake.lib.loginEnvelope`'s lines per account, and `loginSources`' list of key sources it cannot judge to be empty.

**Discharged by**: the obligation's fixtures, each with a mutant.

#### Scenario: A key file source

- **WHEN** a host's configuration authorizes keys through `keyFiles`
- **THEN** its machine check fails, naming the host and the source

### Requirement: The declared fingerprints are computed at the evaluator's build

A derivation SHALL turn the declared lines into fingerprints with `ssh-keygen -lf` and write them into the evaluator's configuration, and nothing evaluated SHALL read that output back.

**Discharged by**: `checks.x86_64-linux.login-envelope`, with a malformed-key mutant.

#### Scenario: A malformed key line

- **WHEN** the fingerprint derivation is given a line whose key does not decode
- **THEN** it fails, naming the line
