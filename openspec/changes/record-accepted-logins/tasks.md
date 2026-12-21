Runtime tests run on pyrite with `--builders ''`; `fleet-ingress` is medium and its whole run, node builds included, has stayed under 5 minutes.

## 1. The record

- [x] 1.1 Add `login_event` to `devloop.tables` (`modules/clan/services/otel-collector/schema.nix`), with `received_at` stamped by the store's pipeline (`writeTime` in `flake.lib.greptimedbLogTable`), `ts` from the record's time, and its 1 MiB queue at the ingress (`_shared.nix`). — verify: `checks.x86_64-linux.test-size-classes` and the machine checks evaluate; `fleet-ingress`'s `loginRecord` reads the rows
- [x] 1.2 Add `flake.lib.sshLoginRecord` and `journald/sshd-login` to the agent role of every collecting NixOS host that runs sshd, with the assertions that sshd is not socket-activated and that the collector keeps the `systemd-journal` group; move the all-boots `journalctl` wrapper to `vanixiets.otelCollector.journalctlAllBoots`. — verify: the receiver is present in cinnabar's, magnetite's and pyrite's evaluated collector settings
- [x] 1.3 Add `checks.x86_64-linux.login-record-parser` with the mutant `fingerprintUncaptured`. — verify: built on pyrite; the operators' records equal the expected ones and the mutant's equal them without the fingerprint
- [x] 1.4 Add the `loginRecord` case to `vmTests.x86_64-linux.fleet-ingress` and its mutant test `fleet-ingress-login-fingerprint-uncaptured`, with their size entries. — verify: both run on pyrite; the case passes and the mutant is rejected in `loginRecord` on electrum's rows
- [x] 1.5 Document the table, the receiver and what the record does not protect against in the operations runbook, and the tests in `modules/README.md`. — verify: `just docs lint`
- [ ] 1.6 Deploy magnetite, then cinnabar, then pyrite, and record per server the backfill's total against the journal's and one whole hour's rows against `journalctl -u sshd.service -g '^Accepted '`. — verify: the counts recorded here with their date

## 2. The declared set

- [ ] 2.1 Add `flake.lib.loginEnvelope` and its fleet obligation in `modules/lib/login-envelope.nix`, registered in `modules/checks/machines.nix`, with fixtures for an extra key, a missing key and a `keyFiles` source. — verify: every machine check evaluates; each fixture fails naming its host and account
- [ ] 2.2 Add the fingerprint derivation and `checks.x86_64-linux.login-envelope`, with the mutants of a dropped line and a malformed key. — verify: built on pyrite
- [ ] 2.3 Document the declared set, its obligation and its check in the operations runbook and `modules/README.md`, landing with the alert. — verify: `just docs lint`

## 3. The alert

- [ ] 3.1 Add `SshLoginWithUndeclaredKey` (critical, `for = "0s"`, on `received_at` within 12 hours, `NOT EXISTS`, `gitea` on magnetite exempt) and the per-host silence warning to `modules/nixos/fleet-alert/rules.nix`, and the declared set's build-time configuration to `modules/nixos/fleet-alert.nix`. — verify: `checks.x86_64-linux.fleet-alert` replays one high-priority post and then none
- [ ] 3.2 Add the fixture rows and one mutant per condition to `alert-rule-sql`, among them a row whose `ts` is three days old and whose `received_at` is now, a mutant that windows on `ts`, and a `publickey` row with a null fingerprint. — verify: run on pyrite
- [ ] 3.3 Add the rule half of `fleet-ingress`'s `loginRecord`: a key in the test's set and one not, and the rendered rule returns exactly the second's row. — verify: run on pyrite, script under 240 s
- [ ] 3.4 Announce the two expected critical posts to the owner, deploy magnetite with the rule, and record that they arrived. — verify: both posts recorded here with their time, or their absence reported as the finding
