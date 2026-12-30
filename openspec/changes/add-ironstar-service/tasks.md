## 1. Module

- [x] 1.1 `modules/services/ironstar/{instance,nixos}.nix`: options, unit, sign-in, nginx, copy and restore (D1 to D7, D10).
- [x] 1.2 `pkgs/by-name/ironstar-instance/` with its size-class entry (D6).
- [x] 1.3 `modules/checks/ironstar-instances.nix`. Verify by evaluating `checks.x86_64-linux.ironstar-instances.drvPath`.
- [ ] 1.4 Build `checks.x86_64-linux.ironstar-instances` and `package-ironstar-instance`.
- [ ] 1.5 Set the measured classes of both once nixbot has three runs of each.

## 2. Documentation

- [x] 2.1 `modules/README.md`: ironstar as the second service described apart from its host.
- [x] 2.2 The runbook `packages/docs/src/content/docs/development/operations/ironstar.md`.

## 3. The program and the runtime test

- [x] 3.1 The build that the stage follows (D13).
- [x] 3.2 `modules/vm-tests/ironstar.nix` with its scripts, the size-class entries of the test and of its evaluation check, and its section in `modules/vm-tests/README.md` (D8). All cases passed on Pyrite on 2026-12-29, in 81 seconds.
- [ ] 3.3 Declare the measured class of both.
- [x] 3.4 `ironstar-instance serve`, `modules/nixos/start-up-system.nix`, their checks and `modules/vm-tests/ironstar-new-build.nix` (D14).

## 4. Before a host depends on it

- [ ] 4.1 The host's backup job for `backupDirectory`, with a check of the newest copy, as for Rauthy's copies (D6).
- [ ] 4.2 What stands in front: name, certificate, and who may reach it (D3, D9).
- [ ] 4.3 The collector's allow-list, if the host is to send telemetry (D7).
