## Why

The question: where do the people who use our products have their accounts, our own people included when they use them as customers do, if the products are at first reachable only from inside, and registration is open from the first day, so that mail is needed?

Products that people outside the fleet will use need accounts, and Kanidm is the wrong place for them. It holds the people and machines the fleet administers; it has no sign-in with Google, asks for a name before a passkey, and does not protect open registration against abuse. One of its published faults in 2026 let any account change every group, so a stranger's account must not live there.

Rauthy is a finished OpenID Connect server in Rust with passkeys that need no name typed, registration by an e-mailed link, and an embedded database. nixpkgs packages it but has no NixOS service for it. This change adds that service, so that any NixOS host can run it, and a runtime test that shows the whole path with a browser.

## What Changes

Decisions tagged `D<n>` are in `design.md`.

- **A typed description of the server, and its rendering for NixOS, `flake.modules.nixos.rauthy`** (D1 to D5), one instance per organisation, several on a host if need be: Rauthy as its own user on the loopback interface, a plain nginx virtual host in front, its state in one directory. It names no host and no organisation and depends on no other service of the host.
- **No passwords** (D6). Rauthy has no switch for that, so the module gives it a password policy that no password satisfies.
- **The first administrator without a password** (D7): created at the first start, registers a passkey through a one-time link, which works without a mail server. A first start that fails leaves no server.
- **Apps as registered clients** (D8), declared in Nix in Rauthy's own format.
- **Secrets** (D9) as `vanixiets.secrets` entries with their entries in the rotation registry, and a way to replace the encryption key.
- **Backup and restore** (D10): Rauthy's own nightly copy in one directory for the host's encrypted backup job, a restore command, and a record of deleted accounts outside the database.
- **A package pin ahead of nixpkgs** (D11), because upstream repairs only its newest release.
- **Two runtime tests**, `vmTests.x86_64-linux.rauthy` and `rauthy-mesh` (D13).
- **The first server** (D15): the instance `main` on magnetite at `auth.scientistexperience.net`, with its public DNS record and certificate, answered to the private mesh only.

Not part of this change: a mailbox, an account at any provider, an app, and opening the server to everyone (D12, D15).

## Capabilities

### New Capabilities

- `sign-in-server-interface` (stratum: `interface`): the module's options, units, secrets, the backup directory and the restore command, and the test that exercises them.
  Trust boundary:
  - What this machine guarantees: it declares the units and settings, and the runtime test shows them with one version of Rauthy, one browser engine and a virtual passkey.
  - What it does not guarantee: that Rauthy itself has no fault; that a real provider or mail server behaves as the test's stand-ins; that a restored backup is useful without the encryption key, which lies elsewhere.
- `product-account-sign-in` (stratum: `behavioral`): what a person with an account can and cannot do: register, sign in without typing a name, never set a password, and come back after losing a passkey.

### Modified Capabilities

None.

## Impact

- New: `modules/services/rauthy/`, `modules/checks/rauthy-instances.nix`, `pkgs/by-name/rauthy/`, `pkgs/by-name/rauthy-instance/`, `modules/vm-tests/rauthy.nix` with its browser script, `modules/vm-tests/rauthy-mesh.nix`, size-class entries, and a section in `modules/README.md`.
- Hosts: magnetite runs the server (`modules/machines/nixos/magnetite/rauthy.nix`). cinnabar probes it from outside. Every member's hosts file and the mesh's resolvers get the name, so each Mac changes at its next activation.
- Upkeep: 21 releases in the twelve months to December 2026, six of them in that December. Each needs its changelog read, the runtime test and a deploy.
- Build: the package is compiled by this repository's CI for x86_64-linux whenever the pin is ahead of nixpkgs.
