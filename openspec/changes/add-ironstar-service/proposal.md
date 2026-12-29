## Why

ironstar is a web application that keeps scientific tables with their origin and runs programs on them: one process, one database file, one folder of tables. It is to run as a service on a NixOS host, where people sign in at Rauthy, the server that `add-rauthy-sign-in-server` adds. Nothing in this repository can run it yet.

## What Changes

Decisions tagged `D<n>` are in `design.md`.

- **A typed description of one ironstar, and its rendering for NixOS, `flake.modules.nixos.ironstar`** (D1 to D3), `vanixiets.ironstar.<name>`, several on a host if need be: its own user, one directory it writes to, loopback only. The description names no host, so that a second file can later write Kubernetes objects from it.
- **nginx in front, or a proxy that something else provides** (D3), by one switch.
- **Sign-in as one option that is absent or complete** (D4). Without it only programs on the same machine reach ironstar.
- **The client at Rauthy declared once** (D5), as a value of ironstar's description that a host with both hands to Rauthy.
- **A nightly copy of database and tables, and a restore command** (D6).
- **Options for the bundled datasets, for the analysis program and for a trial copy with made-up data** (D10), and for the telemetry collector (D7).
- **A runtime test** with a real Rauthy and a browser with virtual passkeys (D8).
- **The stage on magnetite**, an instance with made-up data that runs the last good build and reaches only Rauthy (D9, D12, D13). magnetite does not import it yet.

Not part of this change: the proxy on another host; DNS and certificates; the job that takes the nightly copies off the host.

## Capabilities

### New Capabilities

- `web-application-interface` (stratum: `interface`): the module's options, units, virtual host, copies and restore command.
  Trust boundary:
  - What this machine guarantees: it declares the units and settings, and refuses the combinations the specification lists.
  - What it does not guarantee: that ironstar has no fault, that the sign-in server admits only accounts with a passkey, or that a copy leaves the host.

### Modified Capabilities

None.

## Impact

- New: `modules/services/ironstar/`, `modules/checks/ironstar-instances.nix`, `pkgs/by-name/ironstar-instance/`, two size-class entries, a runbook, and lines in `modules/README.md`.
- Hosts: none until one imports the module.
