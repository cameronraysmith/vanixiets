## 1. Package and module

- [x] 1.1 `pkgs/by-name/rauthy/`: nixpkgs' package at the version of `pin.json`, null where not Linux (D11). Verify by evaluating `packages.x86_64-linux.rauthy.drvPath`.
- [x] 1.2 Build `checks.x86_64-linux.package-rauthy` and `package-rauthy-instance` on a Linux builder.
- [x] 1.3 `modules/services/rauthy/{instance,nixos}.nix` and `pkgs/by-name/rauthy-instance/`: options, unit, first start, secrets, nginx, and the command `rauthy-<name>` (D1 to D10), with `flake.lib.rauthy`. Verify by evaluating `checks.x86_64-linux.rauthy-instances.drvPath`.
- [x] 1.4 `modules/checks/rauthy-instances.nix`: build it.

## 2. Runtime test

- [x] 2.1 `modules/vm-tests/rauthy.nix`, `modules/vm-tests/rauthy/{browser,web,cases}.py` and their size entries (D13). Verify by evaluating `vmTests.x86_64-linux.rauthy.drvPath` with import-from-derivation off.
- [x] 2.2 Run `vmTests.x86_64-linux.rauthy` on Pyrite through `nix-build-locked`, and declare its class from the measured time: 183.13 s on 2026-12-24, before the cases for several apps; large since 2.5.
- [x] 2.4 Run `vmTests.x86_64-linux.rauthy` with the case for the traces of `link`, `restore` and `forbid-passwords`.
- [x] 2.5 Run `vmTests.x86_64-linux.rauthy` with the cases for several apps on one server (D8) and port 80 in a virtual host of its own (D4).
- [x] 2.6 Run `vmTests.x86_64-linux.rauthy-mesh` (D4, D12, D13) before the deploy.
- [ ] 2.3 Set the measured classes of the two package checks, from their builds on Magnetite (D11).

## 3. Documentation

- [x] 3.1 `modules/README.md`: the test in the list of commands and a section, the place of a service in "Where an addition goes", and what a further service supplies.

## 4. Before a host depends on it

- [ ] 4.1 The check of the newest copy, there, fresh and whole, in the job that uploads it (D10), once the form for Kanidm's copy is in `main`.
- [ ] 4.3 Apply the DNS record and see it at public resolvers, then release, then activate the Macs whose people sign in (Migration Plan).
- [ ] 4.4 On magnetite, after its deploy: the certificate is a public one; a device outside the mesh gets the refusal page; the administrator registers two passkeys; one restore of the first nightly copy (D15).
- [ ] 4.2 On the first host with `mail`: with `registration = "closed"`, ask for a new link for an administrator's account on the sign-in page. Set `registration = "open"` only after that mail has arrived (Risks in `design.md`).
