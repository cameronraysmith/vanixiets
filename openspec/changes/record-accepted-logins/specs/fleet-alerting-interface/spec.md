## ADDED Requirements

### Requirement: The undeclared-login rule judges rows by their receive time against the declared set

`SshLoginWithUndeclaredKey` SHALL be an SQL rule on `devloop`, severity `critical`, `for = "0s"`, with one instance per host, account, key type, fingerprint and method among the `login_event` rows whose `received_at` is within the last 12 hours and whose method is not `publickey` or whose host, account, key type and fingerprint match no declared row, tested with an anti-join, never `NOT IN`, so that a row with a null account, key type or fingerprint fires.

**Discharged by**: `vmTests.x86_64-linux.alert-rule-sql`, over fixture rows with one mutant per condition, among them a row whose `ts` is three days old and whose `received_at` is now, a `publickey` row with a null fingerprint and a `NOT IN` mutant; `checks.x86_64-linux.fleet-alert`'s replay; and the rule half of `fleet-ingress`'s `loginRecord`.

#### Scenario: A mutant windows on the login time

- **WHEN** the rule is rendered windowing on `ts` and run over the fixture
- **THEN** its answer differs from the required one in the row whose `ts` is three days old

#### Scenario: A mutant tests membership with NOT IN

- **WHEN** the rule's membership test is a `NOT IN` over the declared rows and run over the fixture
- **THEN** its answer lacks the `publickey` row with a null fingerprint

### Requirement: The undeclared-login rule exempts Gitea's account and may declare a start

`SshLoginWithUndeclaredKey` SHALL leave out the public-key logins of Gitea's account on the host that runs Gitea, taken from that host's `services.gitea`, and MAY declare a start time, `loginJudgedFrom`, absent by default, before which it judges no row by its `ts`.

**Discharged by**: `vmTests.x86_64-linux.alert-rule-sql`, with mutants that widen the exemption to every account or every method, and the rule rendered with a start time with a mutant that ignores it; `checks.x86_64-linux.fleet-alert`'s `declaredLoginsClause` on magnetite's configuration.

#### Scenario: A mutant widens the exemption

- **WHEN** the rule exempts every account on magnetite and runs over the fixture
- **THEN** its answer lacks magnetite's undeclared root login

### Requirement: The undeclared-login rule is not frozen by a host's silence

`SshLoginWithUndeclaredKey` SHALL set `storedEvents` true, and the evaluator SHALL NOT freeze the instances of a rule that sets it while their host reports no `system_memory_usage_bytes`; a rule without the field, or with it false, SHALL be frozen as before.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s leg for a login on a host that reports no memory, with the mutant `storedEventsFrozen`, and its existing freeze legs; `fleet-alert/model.py` under the property test.

#### Scenario: A login on a host whose metrics stopped

- **WHEN** the rule answers an undeclared login on pyrite while pyrite reports no host memory
- **THEN** one critical alert posts at once, and with the freeze applied to the rule nothing posts

### Requirement: The login-silence rule compares each collecting NixOS host's metrics with its login rows

`SshLoginRecordSilent`, a warning rule on `devloop` with `for = "1h"`, SHALL return one instance per collecting NixOS host that has a `fleet.system_memory_usage_bytes` sample in the last 24 hours and no `login_event` row received in the last 24 hours.

**Discharged by**: `vmTests.x86_64-linux.alert-rule-sql` over fixture rows, with a mutant per condition; `checks.x86_64-linux.fleet-alert`'s replay.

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

A derivation built with the evaluator's host SHALL turn the declared lines into fingerprints with `ssh-keygen`, and a second SHALL write them into the evaluator's configuration in place of `SshLoginWithUndeclaredKey`'s placeholder, failing unless the set holds a row and exactly one rule holds the placeholder once; every other rule SHALL pass through unchanged, and nothing evaluated SHALL read either output back.

**Discharged by**: `checks.x86_64-linux.login-envelope`, with a malformed-key mutant; `checks.x86_64-linux.fleet-alert`'s `declaredLoginsClause`, with an empty set, a table without the placeholder and one with two.

#### Scenario: A malformed key line

- **WHEN** the fingerprint derivation is given a line whose key does not decode
- **THEN** it fails, naming the line
