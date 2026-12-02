## ADDED Requirements

### Requirement: The evaluator computes an alert transition for every instance that fires or resolves

`transition.jq`'s `transition($observations; $now; $rules)` SHALL return `events` beside `state` and `posts`: a `fired` event when an instance's phase becomes `firing`, and a `resolved` event when a firing instance becomes `resolved` or is deleted without a resolution post. Each instance SHALL keep `firedAt`, the `$now` of its last `fired` event. The reference model `modules/checks/fleet-alert/model.py` SHALL compute the same events.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s property test comparing `events` and `firedAt` with the model, and its fixture cases for an info instance, a never-posted firing instance and a frozen instance.

#### Scenario: An event is read

- **WHEN** an event is read
- **THEN** it carries `rule`, `instance` (the labels as `k=v` sorted by key and joined by `,`), `host` (the `host_name` label, when present), `severity`, `state` (`fired` or `resolved`), `fired_at` (the instance's `firedAt`) for `resolved`, and `ts` (`$now`), and no annotation or summary text

#### Scenario: An instance resolves by deletion

- **WHEN** an info instance, or a firing instance whose firing post was never made, has been absent for the resolve interval and `transition.jq` deletes it (`modules/nixos/fleet-alert/transition.jq:128`)
- **THEN** `events` holds a `resolved` event for it with its `fired_at`

#### Scenario: A pending instance ends

- **WHEN** an instance that never left `pending` is deleted
- **THEN** `events` holds nothing for it

#### Scenario: firedAt is not the pending time

- **WHEN** an instance with a 300 s holding time becomes pending at t and firing at t + 300
- **THEN** its `fired` event's `ts` and its `firedAt` are t + 300, not its `activeSince` t

#### Scenario: A frozen instance

- **WHEN** a store error freezes an instance that was firing
- **THEN** no `resolved` event is emitted for it while it is frozen

### Requirement: The evaluator appends its alert transitions before posting

`fleet-alert.service` SHALL append each pass's `events` as JSON lines to `/var/log/fleet-alert/transitions.jsonl` (created by systemd-tmpfiles as root's, group `fleet-alert-transitions`, mode 0664, the unit joining that group) after writing the state file and before its first post. `fleet-deadman.service`, which shares `transition.jq` on cinnabar, SHALL NOT append its events; its one rule reports the alerting path itself.

**Discharged by**: `checks.x86_64-linux.fleet-alert`'s evaluator case against its fixture server, which reads the transition file before the recording `ntfy-send`'s first post.

#### Scenario: A pass fires one instance

- **WHEN** the evaluator case runs a pass that fires one instance
- **THEN** the transition file gains one line, and it was written before the recorded post

#### Scenario: A killed run

- **WHEN** the run is killed after the state file is written and before the append
- **THEN** that pass's events are lost, and no later pass emits them again, since the state already records the transition
