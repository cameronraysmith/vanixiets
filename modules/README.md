---
title: Nix module tree
created: 2026-08-25
---

## Nix module tree

Every `.nix` file under this directory is a flake-parts module, discovered automatically by `import-tree` rather than listed in an import set. `import-tree` skips a path with an underscore at the start of any part without a word, so `checks/structure/skipped-paths.nix` fails the gate for a `.nix` file with such a name: what several modules share is a module that sets a value in `flake.lib`, which packages read as `inputs.self.lib`.
Nix code outside this directory stands only in the places the same check names, such as `pkgs/`; a `.nix` file anywhere else in the repository fails the gate.
A module assigns `deferredModule` values into class-organised namespaces, `flake.modules.nixos.*`, `flake.modules.darwin.*` and `flake.modules.homeManager.*`, and host compositions import those named modules.

Adding a file is enough to activate it: there is no registration step, so a file placed in this tree takes effect on the next evaluation whether or not that was intended.
A file must also be tracked by git before a flake build can see it, because flake sources are git-tracked only and an untracked file is absent from the build rather than an error.

This document is the map.
It says what kinds of thing the tree holds and where each lives, where a new addition goes, where order is written, and how a named module reaches a configuration.
It also lists the read-only commands that answer what a configuration is composed of.

These READMEs have the rest, each in the folder it is about; the paths in them are relative to `modules/`, as here:

| Read | About |
|---|---|
| [lib](lib/README.md) | the host registry and accounts on hosts; "Evaluators", with large evaluations and lock bumps |
| [system](system/README.md) | secrets, the shared command-line tools |
| [nixos](nixos/README.md) | rented servers; "The build lock" |
| [darwin](darwin/README.md) | "People's Macs": what needs the owner's word there |
| [checks](checks/README.md) | what a check must carry, the gated checks, fleet obligations, size classes |
| [vm-tests](vm-tests/README.md) | "Where a runtime test runs", and what each test establishes |
| [vm-tests/darwin](vm-tests/darwin/README.md) | clone tests of macOS |
| [clusters](clusters/README.md) | the Kubernetes test clusters |
| [clan/services/nix-builders](clan/services/nix-builders/README.md) | remote builders |
| [home](home/README.md) | homes, and below it the agent programs and skills |

## The unit: a named module, grouped by concern

A named module, `flake.modules.<class>.<name>`, is the unit hosts and homes compose.
Hosts are composed from named aspects over typed entity registries and relation records, terms borrowed from [denful/den](https://github.com/denful/den), which this repository does not use.
A concern is one named thing the fleet does; its modules for each class share one name.
They are written in one file or one directory whose path ends in that name, under the class directory of its classes, or under `system/` when it spans several.

`system/mesh-hosts.nix` is the pattern: one file defining `flake.modules.nixos.mesh-hosts` and `flake.modules.darwin.mesh-hosts` over values both halves read.
A part of a concern is named `<name>-<part>` and lives in the concern's file or directory, as `otel-collector-agent` and `omnigent-host` do.
Every named module carries the key `vanixiets/<class>/<name>`, set by the `flake.modules` declaration in `flake-modules.nix`, so a configuration that reaches it on several import paths applies it once.
A value exported under several names through `flake.lib.exportAs` (`lib/export-as.nix`) carries one key for all of them, `vanixiets/<key>`, so a configuration that imports it under several names applies it once.

## Kinds of thing and where each lives

| Kind | Where | Rule |
|---|---|---|
| Entity registries: hosts, cloud machines, observability rows | `lib/hosts.nix`, `lib/cloud-machines.nix`, `lib/observability-hosts.nix` | one typed record per host; every other host list is derived from the registry or checked against it |
| Relations: an account on a host, a worker on a host | `lib/host-users.nix` (`flake.fleet.hosts.<host>.users.<account>`), `lib/fleet-workers.nix` (`flake.fleet.workers.<owner>.hosts.<host>`) | one record per pair, keyed by both; views from the other end (`flake.lib.hostsOfAccount`, `flake.lib.workerAccountsOn`) |
| People | `home/users/<account>/` | one meta record per account, and the account's home content |
| Settings every machine of a class takes | the `base` aspects: `nixos/base.nix` (the `flake.lib.nixosBaseParts` list), `darwin/base.nix` | one part per concern |
| Kinds of machine | `nixos/hetzner-cloud.nix`, `nixos/gcp-cloud.nix`, `nixos/rented-server.nix` (both providers), `darwin/darwin-workstation.nix` | an import list plus the settings of that kind |
| Features | `nixos/`, `darwin/`, `system/`, `home/<area>/` | one concern per file or directory |
| Judges and obligations | beside the concern they judge, registered as `fleetObligations.<key>` | see `checks/README.md` |
| Glue for clan, home-manager, sops and secrets | `clan/`, `system/home-manager-integration.nix`, `system/secrets.nix` | the only readers of the external system each wraps |
| Checks | `checks/` | the check ladder in `checks/README.md` |
| Runtime tests | `vm-tests/`; a cluster's in `clusters/<name>/tests/` | outside pull-request gating |
| Clusters | `clusters/<name>/` | a list of parts, the machines, and the tests; the directory's name is the cluster's |
| Parts of a cluster | `kubernetes/` | a named module of the class `kubernetes`, with the NixOS half its nodes need in the same file |

## The directory principle

A module lives under the class directory of the classes it defines: `nixos/`, `darwin/`, `home/`, or `system/` when it defines more than one.
The exceptions are registries and pure functions (`lib/`), clan glue (`clan/`), host composition (`machines/<class>/<host>/`), clusters (`clusters/`, `kubernetes/`), the package set (`nixpkgs/`) and flake outputs (`apps/`, `checks/`, `containers/`, `devshells/`, `effects/`, `terranix/`, `vm-tests/`).

- `apps/`: flake apps, invoked as `nix run .#<name>`.
- `brand/`: shared brand assets and palette definitions.
- `checks/`: flake checks; `checks/README.md` gives the check ladder.
- `clan/`: clan inventory, services, and machine registration.
- `containers/`: OCI image definitions.
- `darwin/`: nix-darwin system aspects.
- `devshells/`: development shells; direnv loads the default one.
- `effects/`: deployment effects run outside the build sandbox.
- `home/`: home-manager aspects; the largest subtree, indexed by its own README.
- `lib/`: registries, relations and helper functions shared across modules.
- `machines/`: per-machine composition, binding aspects to hosts.
- `nixos/`: NixOS system aspects.
- `nixpkgs/`: channel selection and the overlay stack. There is one instance of nixpkgs for each system, and every host and home uses it, because each further one is evaluated again.
- `system/`: aspects defined for more than one class.
- `terranix/`: cloud resource definitions rendered to OpenTofu.
- `clusters/`: Kubernetes clusters, one directory each, and the module class `kubernetes` they are made of (`clusters/default.nix`).
- `kubernetes/`: the parts clusters are made of; `kubernetes.nix` beside it belongs to the k3d cluster and shares nothing with them.
- `vm-tests/`: on-demand runtime tests exported as `vmTests.<system>.<name>`, outside PR gating: QEMU VM tests needing `kvm`, and systemd-nspawn container tests needing `uid-range`.

Top-level files configure the flake itself: `flake-modules.nix`, `formatting.nix`, `systems.nix`, `debug.nix`, `kubernetes.nix`, `nixidy.nix`, and `k3d-cluster-config.nix` (the ctlptl configuration of the local k3d cluster, whose node image follows nixpkgs' `k3s`).

## Where an addition goes

| Addition | Where | Example to follow |
|---|---|---|
| Cluster | `clusters/<name>/default.nix` naming its parts, `nodes.nix` with its machines; a host joins by importing `cluster-<name>-server` or `-agent` and setting `vanixiets.cluster.git.url` | `clusters/from-git/` |
| Part of a cluster | `flake.modules.kubernetes.<part>` in `kubernetes/<part>.nix`; what its nodes need is `flake.modules.nixos.cluster-<part>` in the same file | `kubernetes/cilium/default.nix` |
| Host | its record in `lib/hosts.nix`, its composition in `machines/<class>/<host>/default.nix`, and the generated steps of the host-onboarding guide (`packages/docs/src/content/docs/guides/host-onboarding.md`, "Adding a host to the fleet description") | `machines/nixos/magnetite/default.nix` and the `magnetite` record |
| Person | `home/users/<account>/` (`meta.nix`, `default.nix`), an attachment `flake.fleet.hosts.<host>.users.<account>` in `lib/host-users.nix` per host, and a clan user instance in `clan/inventory/services/users/` when the account exists on NixOS hosts | `home/users/janettesmith/` and its attachment `rosegold.users.janettesmith`; for an account on NixOS hosts, `clan/inventory/services/users/cameron.nix` |
| Test account on a Mac | a record `flake.fleet.hosts.<host>.testAccounts.<account>.uid` in `lib/test-accounts.nix`, a `flake.users` profile under `home/users/<account>/` whose `systems` holds the host's system, and an age key generated in the account, recorded in `flake.secretRotation.readerKeys` as `<account>-home-<host>`, with its anchor and rule in `.sops.yaml` | `runner` on stibnite: its record, `home/users/runner/`, the `runner-home-stibnite` anchor |
| Setting every machine of a class takes | a named part, its name added to the class's `base` list: `flake.lib.nixosBaseParts` in `nixos/base.nix`, `flake.lib.darwinBaseParts` in `darwin/base.nix` | `system/nix-download-timeout.nix` defines the part `base-nix-download-timeout` for both classes, listed in both lists; a part of one class only lives in that class's directory |
| Setting every person's home on a class takes | a home module named under `flake.modules.homeManager`, its name contributed to `flake.darwinHomeParts` from the feature's own directory; the integration (`system/home-manager-integration.nix`) imports every listed part into each attached home on a Mac, without naming any | `home/mac-defaults/home-parts.nix` contributes `mac-defaults` |
| Set of aggregates several users take | a named list value in `home/users/lib.nix` beside `flake.lib.defaultAggregates`, which each user's `meta.nix` takes whole and appends only its own aggregates to; no profile restates a list's members | `flake.lib.agentSandboxAggregates`, which `home/users/claude-sandbox/meta.nix` takes followed by `claude-code-hooks`; `crs58` takes `flake.lib.defaultAggregates` followed by `ai` and `herdr`; `development-radicle` is in no list, and a home that runs a Radicle node appends it |
| Feature for some hosts | a named module in the class directory, imported by each host that takes it | `nixos/greptimedb-server.nix` and `nixos/r2-usage.nix`, imported in `machines/nixos/magnetite/default.nix`; no module is a PostgreSQL host role: a service that needs PostgreSQL turns it on (`nixos/omnigent.nix`), and `nixos/postgresql-backup.nix` only backs up a PostgreSQL already running |
| Mac application several hosts take | a named module in `darwin/` (or `system/` with a NixOS half), imported by each host or by `darwin-workstation`, using the nix-darwin service when one exists and a cask otherwise; a host file lists only values that differ by host | `darwin/zeditor.nix`, imported by `darwin/darwin-workstation.nix` |
| Service described apart from the host that runs it | `services/<name>/`: a typed module that knows no host, and its rendering for NixOS ("A service described apart from its host" below) | `services/rauthy/`, `services/ironstar/` |
| Web service nginx serves with a certificate | an entry `flake.fleet.webServices.<public name>` in `lib/web-services.nix`, which names its host and its `reach`, `mesh` or `everyone` (`checks/README.md`, "Who may reach a web service"). Its virtual host goes in the service's own module, its name in `lib/topology-facts.nix`, and its unproxied public record in `terranix/cloudflare.nix` | `nixos/perses.nix` and `obs.scientistexperience.net` |
| App whose people sign in at Rauthy | its client `vanixiets.rauthy.main.clients.<id>`, and `<id>` among the `confidentialClients` in `machines/nixos/magnetite/rauthy.nix`; the client's secret, generated and committed before the release, because Rauthy does not start without the file; its address, as in the row above or, inside the mesh only, as a server on the port of `nixos/books.nix` and a site of cinnabar's Caddy; its nightly copy, as an entry of `ownCopiesOf` in `nixos/postgresql-backup.nix` and `<name>-backup-check` in the host's `notifiedUnits` | `machines/nixos/magnetite/ironstar-stage-address.nix` |
| Server service with roles on several hosts | a clan service under `clan/services/<name>/` importing plain named modules, and its instance in `clan/inventory/services/<name>.nix` | `clan/services/otel-collector/`, `clan/inventory/services/otel-collector.nix` |
| Make a host a remote builder | an entry in `roles.builder.machines` in `clan/inventory/services/nix-builders.nix`, with the settings the existing entries set (`systems`, `maxJobs`, `speedFactor`, `supportedFeatures`, `address`). That role is the only builder path. It provides `nix-grpc-daemon` on port 50051, its client certificates and the dispatchers' trust, the mesh firewall rule and every dispatcher's `nix.buildMachines` entry. It also provides a NixOS builder's `nix-sandbox-reaper` and the daemon's metrics scrape (`clan/services/nix-builders/README.md`) | magnetite's entry in `clan/inventory/services/nix-builders.nix` |
| Hand-entered secret | a `vanixiets.secrets.<name>` entry with a hidden prompt, `files.<f>.deploy = false`, and a script rendering the file the service reads (`system/secrets.nix`; `system/README.md`, "Secrets") | the `greptimedb-r2` entry in `nixos/greptimedb-server.nix` |
| Home tool | a file under `home/<area>/` assigning into that area's aggregate | `home/tools/bottom.nix` into `homeManager.tools` |
| Check | the cheapest rung of the ladder in `checks/README.md` | `darwin/resolver-reload.nix` (an obligation), `checks/sshd-no-keyboard-interactive.nix` (a standalone check) |
| Command people or agents run | its logic in a package under `pkgs/by-name/<name>/`, a `writeShellApplication` listing every command it runs in `runtimeInputs` or a `writers.writePython3Bin`, made an app in `apps/`. Its recipe in the justfile is only a name for it: at most three lines, each one command with no shell control. The recipe runs the app as `.#<app>`, or as `git+file://$PWD?rev=$(git rev-parse origin/main)#<app>` when the package acts on a forge, a remote host, a secret file or the shared jj state or judges the change under review. A command of the dev shell with literal arguments needs no package. `checks/justfile-entry-points.nix` fails on a recipe that holds logic | `pkgs/by-name/clan-update-ask/`, `apps/clan-update-ask.nix` and the `clan-update-ask` recipe |
| Derivation used by an app, the devshell, a check or a host | a package in `pkgs/by-name/<name>/package.nix`, with any script beside it read by the package, consumed as `config.packages.<name>` in apps (`lib.getExe`) and `self'.packages.<name>` in the devshell. A new package generates the check `checks.<system>.package-<name>` (`checks/packages.nix`). That check needs a size-class entry on both gated systems, `x86_64-linux` and `aarch64-darwin`, unless the package file yields null on the systems it does not support (`pkgs/by-name/greptimedb-bin`; `meta.platforms` alone leaves the package and its check on every system). A new package also enters every host's package set through the overlay (`nixpkgs/compose.nix`) and shadows an upstream package of the same name unless listed in `customPackageExcludes` | `pkgs/by-name/vanixiets-docs/`, consumed by `devshells/docs.nix` and `checks/docs-evidence-cache.nix`, with its size classes in `checks/packages.nix`; `nixos/renovate.nix` lists `renovate` in `customPackageExcludes` |

A new app, check or host configuration uses packages from `pkgs/by-name/` and defines no program of its own.
Several packages there replace a version that a flake input supplies, and do so on purpose.
The `structure-aspect-parts` check fails a class-wide part missing from its class's `base` list, and the `compositionRoutes` fleet obligation fails a named module that reaches a host by none of the routes `modules/lib/composition.nix` names.

### A service described apart from its host

`services/rauthy/` is cut in two:
- `instance.nix`, `flake.modules.service.rauthy`: typed options that know no host, unit, user or proxy.
  Settings that depend on each other are one option, so that an illegal combination has no spelling; what the program refuses itself at its start is not typed again.
  What follows is read-only values: a function from the place (address, ports, directories) to configuration file and arguments, the environment, and the secrets with purpose, how a value is made, and whether it may be replaced.
- `nixos.nix`, `flake.modules.nixos.rauthy`: imports the description into a submodule and adds the unit, user, directory, `vanixiets.secrets`, proxy and timers.
  Steps around the start are a program in `pkgs/by-name/`, not text in a unit.

`services/ironstar/` has the same cut, and neither module names the other.
Where a host runs both, the host joins them: ironstar's description gives its client as the value `registration`, which the host assigns to `vanixiets.rauthy.<name>.clients.<id>`, and `signIn.clientSecret` names the entry in which Rauthy's module keeps that client's secret.
The host must leave `force_mfa` in `registration` as it is: ironstar takes `mfa` in a token for a passkey, which holds only while the server admits nobody to this client without one.
`checks.x86_64-linux.ironstar-instances` evaluates such a host.

`machines/nixos/magnetite/totum-stage.nix` is a stage in one file, for an app that has only made-up data here.
Its nightly copies (`nixos/totum-copy.nix`) stay on the host, and are there to try a restore on.
`machines/nixos/magnetite/totum-main.nix` is the real one of the same app, whose code is not public: no input brings it, and the release names its build by the SHA-256 of its store path (`pkgs/by-name/chosen-build`).
What the stage shares with ironstar's stage is in `lib/stages.nix`: confinement, connection rules, the timer that follows the build, the start that tells the collector which build it is, and the virtual host.

## Where order is written

Most definitions merge without an order that matters; where order matters it is written in one place:
- `nixos/base.nix`: `flake.lib.nixosBaseParts`, whose order is the import order of the NixOS base parts, so list options merge their parts' definitions in that order.
- `system/deploy-record.nix`: `activationOrder`, the `mkOrder` priority of each first-party darwin `postActivation` and launchd activation snippet, the deploy record last.
- `nixpkgs/compose.nix`: the overlay stack.
  Each file under `nixpkgs/overlays/` adds its overlays as `nixpkgsOverlaysByName.<name>`, and `overlayOrder` there is the one list of their names, the order they apply in; the custom packages compose over them.
  A name missing from the list, or listed and defined by no file, fails evaluation.
- `home/development/gh-dash.nix`: `prsOrder`, the order the pull-request bindings render in (`C`, `m`, `M`).

## How a named module reaches a configuration

The drawing shows the six ways, called routes, by which a named module comes into a configuration.

```mermaid
flowchart LR
  host["the host's own module"] -->|host| m[named module]
  base["the class's base list"] -->|base| m
  other[another named module] -->|include| m
  clan["a clan service's role module"] -->|clan| m
  gen["a generated module for the host"] -->|generated| m
  home["a standalone home's list"] -->|home| m
```

Every configuration the module system evaluates records its import tree as `graph`, one node per module with `key`, `file`, `imports` and `disabled`; `nixosConfigurations.<host>.graph`, `darwinConfigurations.<host>.graph` and `homeConfigurations.<name>.graph` all exist.
A named module's node has a `file` ending `, via option flake.modules.<class>.<name>`, and its route is the kind of its nearest named or host ancestor:
- `host`: imported by the host's own module, `machines/<class>/<host>/default.nix`;
- `base`: a part of the class's `base` list;
- `include`: imported by another named module, as `darwin-workstation` imports `zeditor`;
- `clan`: imported by a clan service's role module, as the otel-collector `agent` role imports `otel-collector-agent`;
- `generated`: imported by the per-host module `machines/nixos/<host>` that `nixos/mesh-dns.nix` generates, as `mesh-dns/<host>` is;
- `home`: in a standalone home's own list, with no named ancestor.

`just nix composition` prints every route a name arrives by: a name reached by several routes, as `secrets` reaches magnetite by `clan`, `include` and `base`, is printed once with all of them.
The `compositionRoutes` fleet obligation (`lib/composition.nix`, where these kinds are written) judges route kinds for the named modules of every NixOS and darwin host, in their machine checks: it fails on a named module whose route is none of these kinds.
It does not judge unnamed modules (inline modules, srvos, nixos-hardware) or homes, integrated or standalone; and a named module below another named module is `include` whatever alias form imports it.

A home integrated into a host is a submodule of the host's evaluation and has no graph of its own.
Its composition is the standalone home of the same account, plus the integration's class home parts, plus the imports its attachment's fields select, plus the attachment's `extraImports` (`lib/host-users.nix`).
What the commands below report is what the fleet description composes at a commit; what a host runs is that only once it is deployed.

## Read-only commands

- `just nix composition <host-or-home>` prints each named module of a host's or a standalone home's configuration with its route, and for a home the systems it is built for.
- `nix eval` reads one value: `nix eval --raw .#lib.hosts.<host>.class`, `nix eval --json .#lib.hosts.<host>.cloud`, `nix eval .#nixosConfigurations.<host>.config.<option>` or `.#darwinConfigurations.<host>.config.<option>`.
