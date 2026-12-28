---
title: Nix module tree
created: 2026-08-25
---

## Nix module tree

Every `.nix` file under this directory is a flake-parts module, discovered automatically by `import-tree` rather than listed in an import set. `import-tree` skips a path with an underscore at the start of any part; `checks/structure/skipped-paths.nix` names each such path with its reason, and a new one without an entry fails the gate.
Nix code outside this directory stands only in the places the same check names, such as `pkgs/`; a `.nix` file anywhere else in the repository fails the gate.
A module assigns `deferredModule` values into class-organised namespaces, `flake.modules.nixos.*`, `flake.modules.darwin.*` and `flake.modules.homeManager.*`, and host compositions import those named modules.

Adding a file is enough to activate it: there is no registration step, so a file placed in this tree takes effect on the next evaluation whether or not that was intended.
A file must also be tracked by git before a flake build can see it, because flake sources are git-tracked only and an untracked file is absent from the build rather than an error.

This document is the map.
It says what kinds of thing the tree holds and where each lives, where a new addition goes, where order is written, and how a named module reaches a configuration.
It also lists the read-only commands that answer what a configuration is composed of.
Reference sections follow for the host registry, secrets, shared CLI tools, evaluators and the build lock, gated checks, fleet obligations, runtime tests, live steps on a person's Mac and remote builders.

## The unit: a named module, grouped by concern

A named module, `flake.modules.<class>.<name>`, is the unit hosts and homes compose.
Hosts are composed from named aspects over typed entity registries and relation records, terms borrowed from [denful/den](https://github.com/denful/den), which this repository does not use.
A concern is one named thing the fleet does; its modules for each class share one name.
They are written in one file or one directory whose path ends in that name, under the class directory of its classes, or under `system/` when it spans several.

`system/zt-dns.nix` is the pattern: one file defining `flake.modules.nixos.zt-dns` and `flake.modules.darwin.zt-dns` over values both halves read.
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
| Service described apart from the host that runs it | `services/<name>/`: a typed module that knows no host, and its rendering for NixOS ("A service described apart from its host" below) | `services/rauthy/` |
| Web service nginx serves with a certificate | an entry `flake.fleet.webServices.<public name>` in `lib/web-services.nix` naming its host and its `reach`, `mesh` or `everyone` ("Who may reach a web service" below), its virtual host in the service's own module, its name in `lib/topology-facts.nix`, and its unproxied public record in `terranix/cloudflare.nix` | `nixos/perses.nix` and `obs.scientistexperience.net` |
| Server service with roles on several hosts | a clan service under `clan/services/<name>/` importing plain named modules, and its instance in `clan/inventory/services/<name>.nix` | `clan/services/otel-collector/`, `clan/inventory/services/otel-collector.nix` |
| Make a host a remote builder | an entry in `roles.builder.machines` in `clan/inventory/services/nix-builders.nix`, with the settings the existing entries set (`systems`, `maxJobs`, `speedFactor`, `supportedFeatures`, `address`). That role is the only builder path. It provides `nix-grpc-daemon` on port 50051, its client certificates and the dispatchers' trust, the mesh firewall rule and every dispatcher's `nix.buildMachines` entry. It also provides a NixOS builder's `nix-sandbox-reaper` and the daemon's metrics scrape ("Remote builders" below) | magnetite's entry in `clan/inventory/services/nix-builders.nix` |
| Hand-entered secret | a `vanixiets.secrets.<name>` entry with a hidden prompt, `files.<f>.deploy = false`, and a script rendering the file the service reads (`system/secrets.nix`, "Secrets" below) | the `greptimedb-r2` entry in `nixos/greptimedb-server.nix` |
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

## Where order is written

Most definitions merge without an order that matters; where order matters it is written in one place:
- `nixos/base.nix`: `flake.lib.nixosBaseParts`, whose order is the import order of the NixOS base parts, so list options merge their parts' definitions in that order.
- `system/deploy-record.nix`: `activationOrder`, the `mkOrder` priority of each first-party darwin `postActivation` and launchd activation snippet, the deploy record last.
- `nixpkgs/compose.nix`: the overlay stack.
  Each file under `nixpkgs/overlays/` adds its overlays as `nixpkgsOverlaysByName.<name>`, and `overlayOrder` there is the one list of their names, the order they apply in; the custom packages compose over them.
  A name missing from the list, or listed and defined by no file, fails evaluation.
- `home/development/gh-dash.nix`: `prsOrder`, the order the pull-request bindings render in (`C`, `m`, `M`).

## How a named module reaches a configuration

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

## Host registry

Each fleet member is one typed record, `flake.fleet.hosts.<name>` (`lib/hosts.nix`); `flake.lib.hosts` is its read-only alias.
A record declares `system` (null for a phone), endpoints, public addresses, deploy user, services, ZeroTier address, memory, `nixClassic`, `machineCheck`, `stateVersion`, the tincr key exchange `meshCrypto` (default `flake.lib.mesh.crypto`, and `"default"` on a phone, where `"pq"` fails evaluation; `clan/services/tincr/README.md`), and inventory `tags` and `description`.
A Mac's record may also carry `sshClientVersion`, the version `/usr/bin/ssh -V` printed on that Mac (default null; a NixOS host leaves it null and its homes read the packaged openssh's version).
A home renders the post-quantum `KexAlgorithms` (`home/core/ssh.nix`) only when its host's client is 9.9 or later, since an older ssh refuses every connection on reading those names, and `checks.x86_64-linux.ssh-pq-kex` tests that judge.
To turn it on for a newly measured Mac, set `sshClientVersion` in its record to what `/usr/bin/ssh -V` prints there, for example `"10.5p1"`.
Derived from it: `class`, `fqdn`, `address`, `targetHost`, `memoryGiB`, `enrolled` (its clan machine key is committed), `cloud` (from `flake.lib.cloudMachines`) and `primaryUser`.

Every NixOS and darwin host has a machine check, `checks.<system>.nixos-<host>` or `darwin-<host>` (`checks/machines.nix`), which judges every fleet obligation and the host's assertions.
`machineCheck` says what it does with the toplevel: `"build"` (the default) builds it, and `"evaluate"` builds only a text file of its drvPath, as `checks/vm-test-evaluates.nix` does for a runtime test.
`"evaluate"` fails evaluation, naming the host, on a host with no cloud server or whose `cloud.enabled` is true, because a deploy target's toplevel must have been built in CI; scheelite is the one host it is set on.

A record, or a directory under `machines/`, does not mean that the machine is there.
A cloud host exists only while its `cloud.enabled` is true, `blackphos` is a reserved name, and a Mac may be asleep.
Find out before you count on reaching a host or run something on it.

Generated from the registry:
- `flake.lib.machineSystems`;
- the inventory's machines with their tags, description, `machineClass` and NixOS `deploy.targetHost`;
- `flake.clan.machines` with its `nixpkgs.hostPlatform`;
- the collector rows' `platform`;
- the NixOS names of `flake.lib.hostKeys`;
- the ZeroTier controller's external members.

A service takes its hosts from the registry, from the relations in `lib/host-users.nix`, or from the member list of its clan service role.
Do not write a second list of machines for a new service.
Every other host list is derived from the registry, written by hand and checked against it, or left as written; the host-onboarding guide lists them by treatment.
`checks.x86_64-linux.host-list-keys` checks the hand-written cloud table, observability table and ssh logins (`flake.lib.sshLogins`) against the registry.
A cloud row's `serverType` (Hetzner) or `machineType` (GCP) and a record's `stateVersion` have no default.

A Hetzner host's boot loader follows its server type (`nixos/hetzner-cloud.nix`); the `hetznerBootLoader` fleet obligation fails a host that overrides it.
`flake.lib.mkUserContent` and `flake.lib.mkUserInstance` (`home/users/lib.nix`) build the users' content and clan user instances.
`flake.lib.inventoryMembers` (`lib/inventory-members.nix`) gives a service role's members, by clan's own rule over the declared inventory.

### Rented servers

Both provider aspects import `nixos/rented-server.nix`, so every rented server takes it with its provider and no host is named.
clan-core's recommended defaults (`nixosModules/clanCore/networking.nix`) open UDP 5353, multicast DNS, on every interface of every NixOS host, which suits a machine on a home or office network, where neighbours find it by its `.local` name; pyrite keeps it.
A rented server has no such neighbours on its uplink, so the aspect leaves 5353 out of the ports its firewall opens on every interface.

A list definition cannot take an element out of `networking.firewall.allowedUDPPorts`, and replacing the list would drop every port a later module adds.
The firewall builds its rules from `networking.firewall.allInterfaces`, so the aspect instead restates that option from its own default with the one list filtered.
`allowedUDPPorts` itself therefore still reads 5353 on these hosts, and the ports a server opens are read from `allInterfaces.default`.
An assertion fails the host when `allowedUDPPorts` holds no 5353, and evaluation fails if nixpkgs renames `allInterfaces`, so the removal cannot stay behind unnoticed.
With it a server neither answers multicast DNS queries nor receives answers to its own, on any interface: its `<host>.local` name does not resolve for ZeroTier members, the one link on which clan's ZeroTier service turns multicast DNS on.
Fleet names come from the hosts files and the mesh resolvers and do not use it.

### Accounts and workers on a host

People's accounts on a host are declared once, as `flake.fleet.hosts.<name>.users.<account>` (`lib/host-users.nix`).
A record says:
- whether the account is the host's primary person or nix-darwin's admin;
- its darwin uid;
- whether its age key is bridged (NixOS);
- whether its home holds a graph store client token (`omnigraphClient`);
- the Zen profile directory it opts into (`zenBrowser.profilePath`, allowed only on a host tagged `workstation`);
- the serial of the root key's YubiKey that lives at the host and is used from the account (`rootKey.serial`, allowed only on a host tagged `workstation`, on at most one attachment per host and once per serial in the fleet);
- the pair's extra home modules and overrides.

Generated from these records:
- the clan user instances' machine lists (`flake.lib.hostsOfAccount`) and `primaryUser`;
- the omnigraph-access client role, from the attachments marked `omnigraphClient`;
- the smart-card daemon on a NixOS host with a `rootKey` attachment (`nixos/root-key.nix`);
- in the home of the account with a `rootKey`, that YubiKey's public stub, committed as `home/security/root-key/<serial>.txt`, linked by `home.file` at the root identity file `with-root-key` reads; the home assertion and `checks.x86_64-linux.root-key-stub` decode the serial from the stub and fail when it is not `rootKey.serial`;
- through `flake.modules.{nixos,darwin}.home-manager-integration` (`system/home-manager-integration.nix`), each attached account's home, the `hm-sops-bridge` users, `system.primaryUser` and the darwin uids;
- the home parts an attachment's fields select, from `flake.attachmentFieldParts` (`system/home-manager-integration.nix`), a table keyed by field name that each feature fills beside its own modules, as `home/zen-browser/default.nix` does for `zenBrowser`, so the integration names no feature;
- the standalone home checks of `checks/home.nix`.

A host gains a person's account by adding an attachment, never by writing `home-manager.users` or `hm-sops-bridge.users` in its body.
Omnigent worker accounts are a separate relation, `flake.fleet.workers.<owner>` (`lib/fleet-workers.nix`), whose records carry each account's uid on a NixOS host; it generates the omnigent inventory's host roles, each NixOS host's worker accounts and groups, `flake.lib.workerAccountsOn` and the fleet deployer's requesters.

A test account is an account on a Mac that belongs to no person and is used by hand to try a home configuration or an application from a fresh start: `flake.fleet.hosts.<name>.testAccounts.<account>` (`lib/test-accounts.nix`), never also an attachment.
`darwin/test-accounts.nix`, imported by `darwin-workstation`, declares the account to nix-darwin, adds its uid to the integration's activation-time comparison, removes it from `admin` at every activation and warns while it holds a SecureToken.
The file's `testAccounts` fleet obligation fails a Mac on which the account shares its uid, is under the integration, keeps an administrator's or Nix's trust, or has a Dock application the Mac does not install.
The account's home is its standalone `homeConfigurations."<account>@<system>"`, which only the account's own activation writes; `test-account-shell` starts its shell without the Mac's shell contributions and reports the rest (`flake.lib.testAccountConfounders`), and `test-account-reset` empties one application's state (`flake.testAccountAppResets`) or the whole home while the account is logged out.

## Secrets

A module declares and reads secrets through one option, `vanixiets.secrets.<name>` on the NixOS and nix-darwin classes (`system/secrets.nix`), where `<name>` is the generator name:
- to declare, `vanixiets.secrets.<name> = { files.<f> = { owner = …; }; runtimeInputs = …; script = …; }`;
- to read, `config.vanixiets.secrets.<name>.files.<f>.path` (or `.value`, `.exists`, `.placeholder`).

The secrets module gives clan vars only the fields a module set, so clan's defaults decide the rest, and reads clan's values back; `resolved` is the generator as clan evaluated it, for judges of custody.
A generator one of clan's own services declares, such as sshd's `openssh`, is a provided entry: `provided = true`, its files by name only.
`nixos.base` and `darwin.base` import the secrets module; a module evaluated without the base aspect imports it itself, as clan service modules and the modules runtime tests import directly do.

A hand-entered credential is a hidden prompt, `files.<f>.deploy = false` and a script rendering the file the service reads (the `greptimedb-r2` entry in `nixos/greptimedb-server.nix`).
Generators whose script only exits 1, their file filled by `clan vars set`, keep that superseded shape, because changing a generator changes its vars and can prompt again.

Homes see the host's secrets through files their user owns, `config.vanixiets.secrets.<name>.files.<f>.{path,placeholder}`, set by `system/hm-sops-bridge.nix`; a standalone home sees `{ }`.
Committed public values are read through `flake.lib.vars` (`lib/vars.nix`); judges that need clan's whole generator tree read `flake.lib.secretsBackend.generatorsOf`.
`checks.x86_64-linux.secrets-seam-confinement` fails when a module outside these two files names `clan.core.vars` or spells the committed `vars/` layout.
Its list holds the checks and runtime tests that must pin clan itself, each with its reason.

## Shared CLI capabilities

`system/cli-tools/` exports `cli-unix`, `cli-archives`, `cli-network`, `cli-host-inspection` and their `cli-tools` aggregate under each of `flake.modules.nixos`, `flake.modules.darwin` and `flake.modules.homeManager`.
Import the export matching the consumer's module class; packages come from that consumer's `pkgs`.
The aggregate adds jq through its Home Manager module or as a system package.
The exports are opt-in: Omnigent workers import `homeManager.cli-tools`; human terminal declarations stay independent.

`cli-host-inspection` is the exception, serving whoever lands on a host, person or agent: `fastfetch` (`fastfetch --format json`), `nix-info`, `dix` (`dix diff` between two system generations), and on Linux `pciutils` and `usbutils`, all reporting without root.
The NixOS and nix-darwin `base` aspects put it on the system PATH of every account on every machine, root included.
`homeManager.engineering-tools` imports it into every home, including the standalone `claude-sandbox` and `antigravity` profiles, which have no system configuration.
So on every host any account can describe the machine without root, with `fastfetch --format json -s <modules>` (for example `-s os:kernel:cpu:memory`) and `nix-info -m`.
NixOS hosts add `systemd-detect-virt`, `lscpu -J` and `lsblk -J` for virtualisation, CPU and block-device detail.

Worker profiles prefer procps' `kill` over coreutils', matching the supervisor PATH; the shared capabilities impose no worker-specific package priorities.
`checks.<system>.omnigent-worker-capabilities` evaluates the worker module twice in Home Manager.
A valid worker home has its assertions, PATH order, ACP settings, tools, skills and harnesses compared; one composite invalid home must fail with exactly the four guard messages.
Its build confirms that the harness executables exist in the profile and that `playwright-cli` reports its packaged version; it runs no CLI adapters, archive or file utilities, or workflow-tool smoke tests.

## Evaluators

A host's memory alone decides its many-attribute evaluator.
`flake.fleet.hosts.<name>.memoryGiB` (`lib/hosts.nix`) is required for every member that runs Nix, `"unknown"` where nobody has read it; a cloud host's follows its machine type through `flake.lib.cloudMachineMemoryGiB` (`lib/cloud-machines.nix`).
`flake.lib.nixEvalJobsBoundRules` (`lib/nix-eval-jobs-host.nix`) turns it into a bound: the first rule for the host's platform that its memory reaches.

A host with a bound gets iets as `nix-eval-jobs`, capped at the bound's workers and, on Linux, its per-worker `--max-memory-size`.
The bound is the default when the caller gives none and the ceiling when it asks for more.
Stock stays beside it as `nix-eval-jobs-stock`; a host without a bound keeps stock as `nix-eval-jobs` and nothing else.
A host's PATH changes only when that host is deployed, so a server can still have stock as `nix-eval-jobs` after the change reached `main`.
`command -v nix-eval-jobs-stock` succeeds only where `nix-eval-jobs` is iets, which is also how the recipes decide: `just check-ifd` and the local lane of `just check-fast` print `evaluating ... with iets` or `with stock`, while the remote lane prints only `with its nix-eval-jobs`, so run the same `command -v` over ssh to learn what a remote has.

On darwin, `darwin/nix-eval-jobs.nix` installs both names at system level.
Homes install whatever their host chose (`home/development/nix-tools.nix`), so the user profile never shadows it; a standalone home gets stock.

| host | memory | evaluator | bound | lock |
|---|---|---|---|---|
| magnetite | 32 GiB | iets | 5 workers x 3072 MiB | yes |
| galena, scheelite | 32, 30 GiB (declared, not provisioned) | iets | 5 x 3072 | yes |
| pyrite | 16 GiB | iets | 1 worker x 2048 MiB | yes |
| cinnabar, electrum | 16 GiB (declared) | iets | 1 x 2048 | yes, new on cinnabar |
| stibnite | 64 GiB | iets | 3 workers | none on darwin |
| argentum, rosegold | 8 GiB | iets | 1 worker | none on darwin |
| blackphos | unknown (reserved name, no machine) | stock | | none |

### Running a large evaluation, and stopping a process

Every NixOS host imports `nixos/nix-eval-lock.nix`, enabled wherever iets is (an assertion), and both names, `nix-eval-jobs` and `nix-eval-jobs-stock`, are lock-wrapped, because iets fails a whole evaluation when the OOM killer takes one worker.
So a run there, or a remote run on such a host, may print `nix-eval-jobs: waiting for the host evaluation lock held by ...` every 30 seconds while nixbot or another user evaluates.
That is queueing, not a hang, and a second evaluation started beside it only queues too.

On a NixOS host, run a many-attribute evaluation (a check set or a host set) only through these two names as PATH resolves them, as `just check-fast` does, or through `just nix eval-identity`, which builds the same locked packages from a commit's host configuration.
Never call an evaluator there by its store path or build one from a flake: it takes no lock and runs beside nixbot's evaluation.
On magnetite a many-attribute evaluation needs 14 to 18 GiB of the host's 30 GiB, so two at once do not fit: on 2026-11-27 one called by its store path ran beside nixbot's and the host reset.

The Macs have no evaluation lock, and several agents run at once on them, so their evaluations add up: before starting a many-attribute evaluation on a Mac, check `pgrep -fl '(^|/)(nix-eval-jobs(-stock)?|iets)( |$)'` and wait for a running one rather than start a second.
The command is for looking only.
Never stop a process by name or pattern; end only one that you started yourself, by its pid, and never an evaluation that somebody else started.
A written repair step that stops by name, as in the page on [fleet observability](../packages/docs/src/content/docs/development/operations/fleet-observability.md), is a person's to run.
The pattern is anchored to the program name because `pgrep -f` matches a regular expression against whole command lines, and a bare `iets` matches `vanixiets` in the command line of every agent session started in this repository.

### Measurements behind the bounds

Measured on 2026-11-23 at trunk `b9889f23` with nixbot's arguments, through each host's lock, as cgroup `memory.peak`:

| host | scope | stock | iets |
|---|---|---|---|
| magnetite | `checks.x86_64-linux` (226 attributes), 5 x 3072 | 121-131 s | 41-43 s |
| magnetite | the two-system set (338 attributes) | 198 s | 69 s |
| pyrite | `checks.x86_64-linux` | 424-738 s, 4.0-4.6 GiB, at the remote lane's 2 x 2048 | 85-94 s, 5.1-5.5 GiB, at 2 x 2048; 140 s, 3.2 GiB, at 1 x 2048 |
| pyrite | the two-system set (338 attributes) | 759 s, 4.0 GiB | 172 s, 2.7 GiB, at 1 x 2048; 119 s, 4.5 GiB, at 2 x 2048 |
| argentum (8 GiB) | `checks.aarch64-darwin` | 68-74 s, 12.6 GiB, at 4 workers | 15.6 s, 4.8 GiB, at 1 worker |
| argentum | both systems | 232-354 s, 14.4 GiB | 62-111 s, 12.8 GiB footprint, 5.3 GiB of swap, at 1 worker |

On magnetite both evaluators peak at 10.1 GiB, the `user.slice` `MemoryHigh` (`nixos/magnetite-user-slice-guard.nix`), so user evaluations there are throttled rather than bounded by the evaluator.
nixbot's unit is not a user evaluation: its 5 x 3072 iets peaks at 68-72 % of its 20 GiB `MemoryHigh` (`nixos/nixbot.nix`), the unthrottled figure the 30 GiB rule assumes for galena and scheelite.

On pyrite one worker keeps iets below what the stock lane already takes.
That is all a 16 GiB host with a desktop, QEMU tests and, on cinnabar, ntfy, DNS and Caddy is assumed to spare.
On argentum two iets workers exceeded the swap guard on both systems.
On Linux iets' `--max-memory-size` does restart workers: at 256 MiB magnetite's run used 97 worker processes for 5 workers, against 5 at 3072, and peaked 2 GiB lower; on macOS it is inert.
Every iets run gave the same drvPath, system, outputs and error status as stock on every attribute.

#### Planning and recording an evaluation

Plan memory from these peaks, measured on 2026-11-23 with nixbot's arguments:
- on argentum (8 GiB) at 1 worker, `checks.aarch64-darwin` reached a 4.8 GiB footprint and both systems 12.8 GiB with 5.3 GiB in swap;
- on stibnite (64 GiB) at 5 workers, the same two evaluations reached 10.2-10.5 GiB and 17.1 GiB, with 2.2-3.8 GiB per worker;
- on magnetite, user evaluations stop at the 10.1 GiB `MemoryHigh` of `user.slice` and are throttled there.

An evaluation-cost number is evidence only with its conditions.
So every one you record or compare names the evaluator (iets or stock, and its version or input revision), the host, the worker count and memory limit, the attribute scope, and whether another evaluation was running at the time.
Numbers from different evaluators are not comparable: the worker sizing table in `preferences-nix-ci-cd-integration` and the per-check figures in `preferences-nix-checks-architecture` were measured with stock, and iets evaluated the same check sets 3 to 5 times faster on 2026-11-23.
Evaluation-cost measurements are not made on magnetite, which runs CI, the binary cache, telemetry and OmniGraph, but on a host whose bound leaves headroom for them, inside a memory-limited scope.
`preferences-nix-checks-architecture` `references/evaluation-cost.md` holds the protocol.

### What iets refuses, and where it differs from stock

`nix-eval-jobs-stock` is the escape hatch for these, and for nothing else, each refused with exit 1:
- `--help` ("error: unknown flag '--help'");
- a root flake that is not local, such as `github:` or another fetched root;
- `--override-input` and `--override-flake` ("… is not supported by iets: iets evaluates locked flakes only …");
- `--repair`.

It builds import-from-derivation as stock does.
The gate refuses it, because nixbot's unit sets `allow-import-from-derivation = false`, and `just check-ifd` refuses it locally in the same way.
This repository forbids it anyway (`preferences-nix-development` §No import-from-derivation), so remove it rather than switch evaluator.
When one of its workers is killed, by the OOM killer for instance, the whole evaluation fails rather than that worker being replaced.
`--max-memory-size` restarts its workers on Linux and does nothing on macOS, and iets has no garbage collector, so a worker on a Mac grows with everything it evaluates and only the worker count bounds memory.

nixbot's arguments and nix-fast-build's are all accepted: `--gc-roots-dir`, `--force-recurse`, `--max-memory-size`, `--workers`, `--option`, `--flake`, `--check-cache-status`, and `--impure`, `--select` or `--reference-lock-file` when asked.
nix-fast-build passes `--override-input` only when given its own, which no recipe does.
nixbot keeps its own evaluator, `config.services.nixEvalLock.wrap config.vanixiets.nixbot.ietsEvaluator` (`nixos/nixbot.nix`), unbounded by the host table and unchanged in derivation.

### Recipes, and checking that iets agrees with stock

`just check-fast` evaluates with the evaluating host's `nix-eval-jobs`.
Locally it passes it as `--nix-eval-jobs`, because nix-fast-build puts stock first on its own PATH; remotely it relies on the remote's PATH, because nix-fast-build ignores `--nix-eval-jobs` on `--remote`.
`just check-ifd` runs `nix-eval-jobs` from PATH; both print which evaluator ran.

`apps/nix-eval-jobs-identity` (`just nix eval-identity [systems] [rev] [workers] [evaluators]`) is the drvPath-identity oracle, run behind the lock where there is one.
Over `checks.<system>` of one commit, it fails unless the host's `nix-eval-jobs-stock` and `nix-eval-jobs` agree on every attribute's drvPath, system and outputs.
By default it builds both from the commit's host configuration (`vanixiets.nixEvalJobs` on darwin, `services.nixEvalLock` on NixOS, lock-wrapped) with stock Nix.
`evaluators=path` (`--evaluators path`) runs the deployed names instead.

It needs a host with iets and queues on the lock where there is one.
The run prints the evaluator store paths and the pinned iets revision.
Run it on any change to how a host chooses, bounds, locks or wraps its evaluator, and name the result in the change description.
The rule for deploying a host after an `iets` bump is in §Validating a lock bump.

`just drv-diff <before> <after> [allow]` (`apps/drv-diff`) judges a change across commits: with the evaluator fixed, it diffs the drvPath of every host toplevel, home `activationPackage`, `checks.<system>` and `vmTests.<system>` against the change's declared differences.
Run it when one of these is true, and state the reason first:
- the diff does not show which configurations the change reaches (a widely imported `lib` or module, a module moved between aggregates, a change to how hosts or homes are composed);
- a refactor claims to change no derivation.

For a lock bump, the run needs a specific reason found in the bump's source diff.
For any change without such a reason, a lock bump or not, the evidence is the change's own checks and the drvPaths of the hosts and homes it touches, at both commits.
Take those drvPaths with `nix-stock eval --raw`, typed by hand because the recipe narrows only by system.
A system in its `systems` that the flake publishes no checks for at a commit, as aarch64-linux, is dumped there as an empty map, so `systems="x86_64-linux aarch64-darwin aarch64-linux"` still runs; the flake publishes `checks` only for `flake.lib.gatedSystems` (`systems.nix`).

A host running the fleet-alert evaluator (magnetite) renders `flake.lib.checkSizes` into `CheckOutgrewItsClass` and `ChecksReadyToClassify`, so adding or re-classing a check changes its toplevel.
The table reaches the toplevel only through `services.fleet-alert.evaluator.checkSizes`.
drv-diff evaluates such a host's after toplevel with the before commit's table.
When the drvPath from that evaluation equals the before drvPath, drv-diff lists the host, and its `nixos-<host>` check, as "explained by the size table", with no allow-list entry.
Any other difference, or a failed evaluation, stays undeclared (`nix run .#drv-diff -- --help`, "Size table").
The evaluation with the before commit's table, 13 to 15 s for magnetite on stibnite, runs only for a host whose toplevel differs, so a run in which no host differs pays nothing for it.
`checks.x86_64-linux.fleet-alert` renders the same table and is declared in the change's allow-list as before, as is a re-classed or added check's own difference.

### Validating a lock bump

A lock bump, of `iets`, `nixpkgs` or any other flake input, is validated in proportion to what it changes, so its source diff is read before anyone chooses validation beyond nixbot's checks for it, and before any expensive run.
A bump that nixbot built green needs no reading before it merges, and the updaters switch auto-merge on for theirs.
The exceptions, which `gh-queue-open-prs` must not be used to enqueue in bulk, are in `packages/docs/src/content/docs/about/contributing/ci-cd-setup.md` §Which updates merge by themselves.
For `iets`, the reading required below before the first deploy or home activation that carries the new iets still applies.

The source diff runs between the old and the new revision `flake.lock` locks for the input, read in the input's copy under `$(ghq root)`: `ghq-sync <url>` acquires a missing copy and `ghq-sync --hydrate <rev>` fetches each revision's contents (the `dependency-source-acquisition` skill).
Whoever validates the bump posts the reading as a comment on the bump's pull request: the two revisions, what changed, and the checks that change calls for.
An expensive run, `just nix eval-identity` or the whole-fleet derivation comparison `just drv-diff`, needs a specific reason found in that diff and is never scheduled blind.
A `nixpkgs` bump that nixbot built green needs no `just drv-diff` unless its diff gives a specific reason.
A bump whose diff calls for no further check deploys like any other change, and a host that misbehaves after it rolls back to its previous generation.

A bump of the `iets` flake input is merged on nixbot's checks like any other input.
nixbot evaluates a pull request with the iets in magnetite's deployed configuration, not the one the pull request brings, so the merge changes no host's evaluator.
The new iets starts evaluating by three routes:
1. a host's `nix-eval-jobs` at that host's deploy;
2. the primary user's `nix` at a home activation on a host where classic mode is on;
3. `nix` inside this repository's dev shell, on such a host, at the first entry on a commit that has the bump.

Before the first two, read the `iets` source diff between the old and the new revision `flake.lock` locks for it, as every lock bump requires.
`just nix eval-identity` passes at the bump's commit before either route when that diff touches what decides a derivation: evaluation semantics, primops, derivation construction, hashing, store-path computation, or the lock and fetcher logic that decides a source's hash.
A diff that touches none of these needs no run, and the bump deploys like any other input.
Enforcement of restrict-eval or allowed-uris counts as touching none of them, because its fault is a loud `forbidden` error rather than a different derivation, and so do credential handling, tests and documentation.
Whoever validates the bump posts the reading as a comment on the bump's pull request (branch `update-iets`), merged or not: the two revisions, the paths that changed, whether any decides a derivation, and the `just nix eval-identity` result when one ran.
The third route has no gate: between the merge and that reading, `nix` in the dev shell on such a host is an iets no one has judged.
That iets can affect drvPaths computed there and never what a host runs, since every deploy path evaluates with stock Nix.
A difference the oracle finds is a finding: report the attribute and both drvPaths on the bump's pull request, and do not pin, exclude or rewrite anything to make the two agree.

### What the checks judge

Every machine check (`checks.<system>.nixos-<host>`, `darwin-<host>`) judges its host's evaluators with `flake.lib.nixEvalJobsObligations`:
- its bound is the table's;
- its system PATH holds iets at that bound, and `nix-eval-jobs-stock` exactly where there is one;
- the lock is enabled where iets is;
- no home installs another evaluator;
- nixbot evaluates with lock-wrapped iets at the host's bound and names it in its records.

The lock module's own assertion rejects any unwrapped evaluator on a profile or service PATH.
`checks.x86_64-linux.nix-eval-jobs-iets` holds what does not depend on a host:
- the rules (a Linux bound without a memory limit fails it);
- the lock's judgement (an unlocked iets on nixbot's PATH, or an unlocked stock alias, fails it);
- the per-host judgement over a magnetite fixture and its mutants;
- the bounded wrapper run against a stub.

### iets as `nix` for an opted-in user

For the primary user of a host with `flake.lib.hosts.<name>.nixClassic` (`lib/hosts.nix`; stibnite only, as a trial), `home/development/nix-classic.nix` makes `nix` iets' classic mode on the user PATH and in this repository's default dev shell.

#### Detecting it

`nix-stock` beside it is always the real Nix, and only the `nix` name changes: `nix-build`, `nix-instantiate`, `nix-shell` and the rest stay the real Nix's own.
It is in effect when `command -v nix-stock` succeeds and `~/.config/nix-classic/enabled` exists; the dev shell carries the wrapper on every host but evaluates with Nix unless that marker exists and the caller is not root.
Root, every other user and every other host get stock Nix, and a shell or agent started before the host's activation keeps its old PATH until restarted.

#### What evaluates in iets

`nix eval`, `nix build`, `nix develop` and `nix derivation show` evaluate in iets, which on stibnite on 2026-11-23 evaluated a cold host toplevel 5.8-7.6 times faster than stock at about the same peak memory, roughly 2.4 GiB per toplevel.
Anything classic does not implement, including `nix flake check`, `show`, `lock` and `metadata`, `nix run`, `nix shell`, `nix profile`, `--json`, `--apply`, `--dry-run`, `--profile`, `--override-input` and `--version`, prints `iets: falling back to nix: <reason>` and re-runs the real Nix with the same arguments and environment.
That line is not an error and its result is stock Nix's: do not retry the command or reshape it to avoid the fallback.
A call iets evaluates itself prints `setting 'accept-flake-config' is ignored`, which is also harmless, because this flake's `nixConfig` carries only substituters and keys.

The wrapper is `flake.lib.nixClassic` over `flake.lib.fleetNix`, the value the hosts' `nix.package` and the dev shell also take.
For root, or without the marker, it execs the fleet's Nix with the same arguments and environment, so CI, the cloud sandbox and other users see no change.
Classic evaluates only with `plugin-files` emptied, which the wrapper does for iets alone.
A fallback and `nix-stock` run the real Nix with its own configuration, grpc dispatcher plugin included, and builds go through the daemon to the remote builders as before.

What a host, a cluster or a gate consumes is still evaluated by stock Nix:
- nh (the `.#darwin`, `.#os` and `.#home` apps behind `just activate` and `just host darwin`, `os` and `home`, and the dev shell) and nixidy (`packages.nixidy`, the `nixidy-*` apps) are `flake.lib.withFleetNix`, with the fleet's Nix first on their PATH;
- `just agents skills-index` calls `{{nix_stock}}`, and the `.#k3d-full` app behind `just k3d up` and `just k3d down` carries `pkgs.nix`;
- `darwin-rebuild` sets its own PATH, `clan` prepends its own Nix, `nix-fast-build` its stock evaluator's, the bootstrap and cloud-sandbox apps carry `pkgs.nix`, and `nix run` always falls back.

`checks.x86_64-linux.deploy-stock-nix` asserts the first two against the wrapper, and that every home's nix-direnv is `flake.lib.nixDirenv`, which calls the fleet's Nix by absolute path.
Through classic, each nix-direnv call's `--no-warn-dirty` would reach the real Nix with one notice per call, about 95 lines per dev shell rebuild here.
iets prints that notice unconditionally (`log::line`, no quiet setting), so a caller that only ever falls back is pinned rather than its notices hidden.

`just nix eval-identity` also runs `apps/nix-classic-identity`, which fails unless stock Nix and classic agree on the drvPaths and whole `.drv` closures of every host system, every home activation package and the default dev shell.
Upstream's open numtide/iets#359 lists evaluation differences; where iets fails and Nix succeeds, the oracle would report it.
Where iets succeeds and Nix fails, the constructs are unused by this repository's modules and out of the wrapper's reach, since it takes over `nix` only.
They are `${''…''}` names in `rec`, `<nix/derivation.nix>`, `__json`, `fetchClosure` and `nix-instantiate`'s walk.
So for configurations stock Nix evaluates without error, none changes a result.
That oracle is part of the run §Validating a lock bump requires before a host is deployed or a home activated with an `iets` bump whose diff touches what decides a derivation.
A difference the oracle finds is a finding to report, as for the `nix-eval-jobs` oracle.
That evaluation of every host system took about 13 minutes on stibnite on 2026-11-23.

#### The traps

`nix eval` and `nix derivation show` in iets compute a derivation's path without writing its `.drv` file to the store, whereas stock Nix writes it unless given `--read-only`.
So the path `nix eval --raw <attr>.drvPath` prints is not valid for a later store operation such as `nix build '<drv>^*'` (with or without `--eval-store auto --store ssh-ng://…`), `nix-store --realise` or `nix copy --derivation`, all of which fail with `path '<drv>' is not valid` or `failed to obtain derivation`.
Take a drvPath you will hand to such a command from `nix-stock eval --raw <attr>.drvPath`, or from `nix path-info --derivation <installable>`, which always runs stock; `nix build` in iets does write the `.drv` files of what it builds.

Every entry point that produces what a host runs already evaluates with stock Nix internally: nh in the `.#darwin`, `.#os` and `.#home` apps behind `just activate*` and in the dev shell is wrapped by `flake.lib.withFleetNix`, which `checks.x86_64-linux.deploy-stock-nix` asserts; and `darwin-rebuild`, `clan` and `nix-fast-build` (`just check-fast`) put their own Nix first.
Do not add `nix-stock` to those recipes, and do not bypass them with a hand-rolled `nix build` of a configuration followed by activation, which would evaluate with iets what then runs on a host.

Use `nix-stock` yourself in three cases:

- When you produce anything a host, cluster, cloud account or release will consume outside the recipes above, such as a store path to copy to a machine, a rendered manifest, or a release artifact.
- When a result disagrees with CI or a path CI built is unexpectedly missing from the binary cache. A different drvPath misses the cache, so an unexpected local rebuild of something CI already built is a possible evaluator divergence: compare `nix eval --raw <attr>.drvPath` with `nix-stock eval --raw <attr>.drvPath` and report both paths rather than working around the rebuild.
- When you measure evaluation cost for comparison with earlier numbers, all of which were measured with stock Nix.

#### The switches

`rm ~/.config/nix-classic/enabled` turns classic off at once for every shell and agent of that user until the next home activation, and `IETS_NIX_FALLBACK=always` turns it off for one environment; removing the host from `nixClassic` turns it off permanently.
Flipping either switch changes what every other agent on the host runs, so never do it silently: say in your report that you did it and why.
iets' tracing cache is off by default (`IETS_CACHE=1` turns it on for one run), because a cache hit is only as right as iets' record of the files an evaluation read.
Without the cache, every call is still a full evaluation at the speed above.
With it, a gap in iets' record would return a stale result without any sign.
Do not set `IETS_CACHE` in a shell profile, recipe or environment file to make repeated calls faster.

### The build lock

Builds have a lock of their own.
On every NixOS host with the evaluation lock (magnetite, pyrite, cinnabar and electrum as of 2026-11-27; galena and scheelite once provisioned), `nixos/nix-build-lock.nix` installs `nix-build-locked`.
A build started in a shell on such a host, by root or an ordinary user, runs through it: `nix-build-locked nix build -L --no-link .#checks.x86_64-linux.<name>`, `nix-build-locked nix-fast-build …`.

It enforces the host's two build rules, and this is where they are stated:
- one build at a time, under an exclusive flock on `/etc/nix/build.lock`;
- no build started while `some avg60` in `/proc/pressure/memory` is 20 or more.

It checks pressure, takes the lock, checks again and releases the lock if pressure rose, so a build waiting on pressure does not hold up the queue.
While waiting it prints one of these every 30 seconds:
- `nix-build-locked: waiting for the host build lock held by <user> pid <pid> since <time> (<command>)`
- `nix-build-locked: waiting for memory pressure to fall: some avg60 … is <value>, at or above 20`

After an hour of waiting it exits 75 without building; otherwise it execs the build, whose exit status is its own, and the lock is released when the build and everything it forked exit.
`services.nixBuildLock` holds the lock path, the threshold (`pressureThreshold`) and the bound (`maxWait`, seconds).
The lock files are tmpfiles `f` lines at 0444 root, like the evaluation lock's.
Every user can take the lock on a read-only descriptor, none can truncate, replace or remove it, and the wrapper never creates or deletes them.

On magnetite `/tmp/cam124-build.lock`, which sessions took with `flock` before the command existed, is a root-owned symlink to `/etc/nix/build.lock` (`services.nixBuildLock.legacyLockFile`, excluded from the /tmp age cleanup).
A session still doing `exec 9</tmp/cam124-build.lock; flock 9` and `nix-build-locked` therefore wait for each other.
Such a session appears in the waiting line only as a build whose process is not visible, and it checks no pressure, so new sessions use the command.

Only builds started through the command take the lock; nixbot's builds, builds dispatched to the host as a remote builder and `nix build --store ssh-ng://…` from another host go to its daemon directly.
So does `just host repair`, on purpose: a repair of magnetite or pyrite does not wait for the build lock, and may run beside a build that holds it.
`checks.x86_64-linux.nix-build-lock-rehearsal` (`checks/nix-build-lock-rehearsal.nix`) runs the wrapper against a stub build and a pressure fixture.

While a round of builds runs, nothing large is copied to a builder's store or deleted from it, because that holds up the store and the disk for all its builds.

## Gated checks that need no runtime host

`checks.x86_64-linux.zerotier-mss-clamp` compares zerotier controller and peer role membership with `TCPMSS --set-mss 1300` in each nixosConfiguration's firewall commands.
`checks.x86_64-linux.zerotier-mss-clamp-hooks` runs the clamp's iptables hooks against a stub and requires each to exit with the status of a failing listing, deletion or insertion.

`checks.x86_64-linux.structure-fleet` and `structure-home-configurations` (`checks/structure/flake-shape.nix`) pin the inventory's machines with their classes, and the names of `homeConfigurations`, to literals, because the asserts in `checks/machines.nix` only make the machine sources agree with each other and miss a machine or user dropped from all of them.
Adding or retiring a machine or user means updating those literals.
`checks.x86_64-linux.home-module-exports` (`checks/validation.nix`) requires every primary user's `contentPrivate` slot to resolve to a non-empty configuration, and `secrets-encryption-integrity` beside it requires every file under `secrets/` (dotfiles aside) and every clan vars `secret` file to be sops-encrypted in its format.

nixbot requires every check of `checks.x86_64-linux` and `checks.aarch64-darwin`, the darwin ones included, and `checks.x86_64-linux.nixbot-wiring` fails when the checks carry hercules-ci's `ignoreFailure`, which nixbot reads per job to keep a failure out of the build status.
Such a modifier is applied set-wide, so the check inspects one representative check on each of the two gated systems.

### Fleet alerting and ntfy

`checks.x86_64-linux.fleet-alert`:
- runs `promtool` over the PromQL rules rendered by `nixos/fleet-alert/rules.nix`;
- replays canned PromQL and SQL answers per rule database through a loopback fixture server against the evaluator in `nixos/fleet-alert.nix`, with a recording `ntfy-send`;
- compares `nixos/fleet-alert/transition.jq` with a Python reference model under a derandomized Hypothesis test;
- runs the dead-man against a loopback ntfy stand-in, configured from the module's option defaults.

It keeps only the relations between the two hosts: the dead-man polls the heartbeat topic the evaluator posts to, both post to the same alert topic, and the dead-man watches magnetite's evaluator.
Relations within one host are module and host assertions, so evaluating that host fails when one breaks.
On the host that enables the dead-man:
- its URL is ntfy's listener;
- ntfy's access entries refuse anonymous writes to the heartbeat and alert topics, let `alerter` write both and decide no host-named topic;
- the dead-man is ordered after `ntfy-sh`, `caddy` and `zerotierone` without wanting them.

With a token set, `nixos/observability-notify.nix` requires every notified unit's resolve hooks to run under the token file.

`checks.x86_64-linux.ntfy-provisioning` runs the `ntfy-alerter` generator from `system/ntfy-alerter.nix` and cinnabar's `ntfy-alerter-env` generator in the sandbox.
It checks the rendered token, password hash and cinnabar's access entries before ntfy could refuse them at start.
ntfy's enforcement of the access entries, its rate limiting and the rules against real series are verified at deployment, not by these checks.

`checks.x86_64-linux.ntfy-tls-verification` scans `modules/` and `pkgs/` for an `ntfy.zt` client passing `-k` or `--insecure` or undeclared, and runs `flake.lib.caddyRootCheck` over roots made in the sandbox.
It does not observe the chain caddy serves; cinnabar's weekly `caddy-root-check` verifies that.

Its clause D reads at evaluation the `NTFY_URL` exported by each darwin sender's `ntfy-send`: each Mac's launchd notify jobs and each home-manager user's tools and hooks.
It fails naming any sender whose host is a `.zt` name.
macOS Local Network privacy refuses ZeroTier's `feth` to a store binary whose responsible program holds no grant, such as an agent session under herdr.
Macs therefore use `ntfy.vanixiets.internal` over tincr's tunnel (`pkgs/by-name/ntfy-send/package.nix`).

`caddy-root-from-vars`, built with cinnabar's toplevel, adapts caddy's configuration and compares the configured root with the vars and the recorded fingerprint.

### Dev loop

`checks.x86_64-linux.devloop-queries` applies the nixbot input's migrations to a sandboxed PostgreSQL and creates the two reader roles with the column grants `nixos/devloop-collection.nix` renders.
It loads fixture rows and runs the two export queries as `opentelemetry-collector` and the reconcile's queries as `devloop-reconcile`.
It requires:
- `abandoned` to be true only for the row carrying `flake.lib.devloopCollection.abandonMarker`, the error nixbot wrote until 2026-11-25, so the marker now matters only for rows stored before then;
- no result cell to contain a fixture error string;
- `outputs_out` to be empty for a null `outputs`;
- `built` to be true for the shortest log that announces the attribute's build, and false for one a byte shorter and for the upload's line alone;
- the length that `built` compares with to be what the fleet's Nix prints for a build;
- `built` to be false for a build stored without a log size, and empty, never false, for a row without a derivation to compare;
- the build query to carry each build's `commit_sha` and `merged_pr_number`, the number nixbot keeps when a push to `main` or a merge-queue batch takes over a pull request's build and clears its `pr_number`;
- the five-minute overlap and tied rows to be read.

It rejects the mutants `renameCached`, `selectError`, `grantWithoutError`, `errorUnderAlias`, `builtIgnoresPath`, `builtExcludesShortest`, `builtNullReadsFalse`, `reconcileGrantWithoutFinishedAt` and `currentFinishIgnoresDuplicates`.
`checks.x86_64-linux.devloop-reconcile` runs `flake.lib.devloopReconcile`'s own script over one fixed day against stubs of psql, journalctl and the store, and judges its exit status and its C10 line, alert transitions with and without labels.
It requires the day to pass with every transition stored and to fail with one unlabelled transition missing from the store, and it rejects the mutant `emptyInstanceKept`.
After a change to the reconcile job, run it first: it takes seconds, while `devloop-ingest` and `devloop-ingest-reconcile` (§On-demand VM tests) take minutes.
`checks.x86_64-linux.fleet-alert` also replays `PullRequestQueueWaitBurn` against `devloop` through the fixture server's `/v1/sql` and requires each rule's query to reach its own database.
The receivers, the store's pipelines and `devloop-reconcile` against the real store are verified by `devloop-ingest` and at deployment, not by these checks.

The change-flow view classifies a build's lane from `ci_build` alone: `pr_number` or `merged_pr_number` on any of the build's rows, or `commit_sha` equal to an `enqueued PR` head in `mq_event`, joined when the panel runs, so a queue entry stored after the build still counts.
No query of that view reads `ci_attribute` except `failing-checks`, within the panel's range; `perses-greptimedb` asserts that bound over the view file.
`devloop-classify-builds` is run by hand on magnetite, once after each deploy that changes the `ci_build` export query, with the view closed.
From a build's attribute rows it writes the repository and the commit onto `ci_build` rows stored without them, and the pull-request number into `merged_pr_number` on rows with neither number, leaving `pr_number` nixbot's.

### Releases

`checks.x86_64-linux.release-record-rehearsal` runs `release-record` against a local repository. That program records the releases on `deploy` and the branch's head for the telemetry store. The first cases are no `deploy` branch, and two releases under an unsigned head. Three more are a head signed by a key that is not a steering key, a signed commit that names no `main` commit, and a branch on which nothing verifies. The last are a head that holds all of `main`, and an outage shorter and longer than an hour.
Each mutant must fail exactly the cases listed for it.
Its output, that repository with throwaway keys, is what `devloop-ingest`'s `releaseRecord` case collects.

The rules that read the two tables are bounded for the store's 512 MiB per query. `release` gains one row per release and is read whole. `deploy_head` gains 96 rows a day and is read for 30 days by `DeployHeadUnverified` and for one day by `ReleaseAwaited`.

### Login record

`checks.x86_64-linux.login-record-parser` runs `flake.lib.sshLoginRecord`'s operators, the ones `journald/sshd-login` runs on every collecting NixOS host, in a sandboxed collector over recorded journal entries of sshd's `Accepted ` lines: RSA, Ed25519, an Ed25519 security key, an IPv6 source, a certificate, a password login and a garbled line.
It runs `flake.lib.ternAttachRecord`'s operators over Tern's login lines the same way.
It requires the records to equal a literal, the garbled line among them as `method = "unparsed"`, and rejects the mutant `fingerprintUncaptured`, whose records must equal the literal without the fingerprint.
A real sshd's lines, the store's `received_at` and the route through both collectors are verified by `fleet-ingress`'s `loginRecord` case, not by this check.

`checks.x86_64-linux.fleet-alert` replays `SshLoginWithUndeclaredKey`'s answer for one login, which must post one `[FIRING] SshLoginWithUndeclaredKey <host>` at priority high carrying the account, key type, fingerprint and method and nothing on the next run, and `SshLoginRecordSilent`'s, which must post once at priority default after its hour.
The login rule sets `storedEvents`, so `transition.jq` does not freeze it while its host reports no host memory: a login answered for a host that reports none must post at once, and the mutant `storedEventsFrozen`, the freeze applied to it, must post nothing.
The check's `declaredLoginsClause` runs `flake.lib.fleetAlertDeclaredLogins`, which writes the declared set into the evaluator's configuration at build time.
The clause requires:
- over fixture rows, the login rule's expression to equal the rule rendered with those rows, and every other rule to pass through byte for byte;
- the program to refuse an empty set, a table with no placeholder and one with two;
- magnetite's configuration to hold the real set, and Gitea's account as the one exemption.

`checks.x86_64-linux.login-envelope` requires the real set to hold root's keys on every collecting NixOS host and none for Gitea's account on magnetite.
The rules' SQL is run on a real store by `alert-rule-sql` and, against a real sshd's logins, by `fleet-ingress`'s `loginRecord` case.

### Collector envelope

`checks.x86_64-linux.otel-envelope` needs no running collector.
It runs the script of `flake.lib.otelEnvelope`, which `otel-envelope.service` runs on every agent host, against recorded collector telemetry from a loopback stub, one case per sequence of runs on a fresh state directory.
It establishes each envelope clause, `C1` to `C4`, against the recorded counters, queues and targets, and the darwin `C5` against recorded `top` text.
It requires each marked mutant of the script to fail its case, and holds the hourly budget clauses to minute `00` and to a host given a `budget`.
The real collector's telemetry and the budget's queries against a real store are verified by `fleet-ingress` and at deployment, not by this check.

### Darwin collection

`checks.x86_64-linux.otel-collector-darwin` needs no darwin host.
It renders stibnite's agent and `otelcol-process` configurations from `flake.lib.otelCollectorDarwin` with `flake.lib` data only.
It validates each with the root pin's Linux `otelcol-contrib`, the same version the darwin jobs run.
It establishes, each with a mutant that must fail its own case:
- the darwin clauses of ADR-003's collector-configuration regulator over those configurations: loopback listeners, the six disabled process attributes, no listener or credential in `otelcol-process`, the strict disk and filesystem include lists;
- the probe's label selection and its parser over `launchctl print` and `smartctl` output recorded on stibnite;
- the notifier wrapper's `FAILED` and `RESOLVED` episodes over a recording `ntfy-send`;
- the process filter keeping the fleet's own executables below the darwin floor.

It establishes nothing about a darwin process starting: launchd loading the jobs, and the collector running on macOS and reaching the ingress over ZeroTier, are observed at stibnite's activation.
Relations within stibnite are assertions in `darwin/otel-collector-agent.nix`, which stibnite's evaluation and nixbot's `checks.aarch64-darwin` evaluate.

## Fleet obligations in the machine checks

Every judge a machine check asserts is one `fleetObligations.<key> = { classes; failures; }` entry (`lib/fleet-obligations.nix`, a flake-parts option, not a flake output), registered as `checks/README.md` ("The ladder") describes.
`checks/machines.nix` folds every entry whose `classes` (default both) contain a configuration's class into that configuration's check.
It fails with `Fleet obligations unmet on <host>:` and one `<key>: <message>` line per unmet message, then the host's own failing assertions.
Every machine check asserts that the literal `registeredObligations` list equals the registry's keys.
`flake.lib.mkJudgeCheck` and `flake.lib.judgeCases` (`lib/judge-check.nix`) name each wrong fixture case with its expected and actual count and the judge's messages.

### Opened ports

`topologyPorts` (`lib/topology-ports.nix`; fixtures in `checks.x86_64-linux.topology-ports`) judges each NixOS host that `flake.lib.topologyFacts` declares, and fails a rented server (a host with a cloud record) it does not declare; one that serves nothing has `services = [ ]`.
It fails when the ports the record gives the host on every interface, from its declared services and from `flake.lib.topologyRolePorts` for the clan service roles it holds, differ from the evaluated `networking.firewall.allInterfaces.default` in either direction, TCP, UDP and ranges alike.
It also fails when the host enables a unit that `flake.lib.topologyNotStarted` lists for it.
A port opened on one interface by its name is outside the comparison; today those are mesh and container interfaces only, never an uplink.
It reads the configuration only: what a deployed host listens on is read on the host.

### Deploy record

Through `flake.lib.deployRecordObligations`, the six x86_64-linux NixOS machine checks (cinnabar, electrum, galena, magnetite, pyrite, scheelite) and the darwin machine checks require the deploy-record snippet in the activation; scheelite's check evaluates its toplevel without building it.

The judge also requires the activation to read the previous system before anything relinks `/run/current-system`; on NixOS the record runs before the relink.
On darwin `preActivation` reads it before launchd reloads nix-darwin's `activate-system`, which links `/run/current-system` to the already updated profile, so a later read would record the new closure as the previous one.
On darwin the record must also be the last `postActivation` snippet, with only blank or comment lines between it and the relink.
`checks.x86_64-linux.deploy-record-order` runs that judge over fixtures and its mutants, and runs the record script with and without the earlier read and with a system profile link that does or does not resolve to the activated system (the line's `generation`).

Every line reaches the file through `deploy-record-append` (`pkgs/by-name/deploy-record-append`), which is installed on every host.
It holds `/var/log/deploy-record.jsonl.lock`, takes a `kind` and stamps `ts` at millisecond precision.
When the clock is not later than the last line's `ts`, it stamps 1 ms after that, because `devloop.deploy_record` keeps one row per host and timestamp.
The same check runs it under a frozen clock, and while another process holds the lock, which it waits for, saying so once on stderr.

A line written before `kind` existed is an activation. Readers take the newest line carrying a `closure` (`flake.lib.deployRecordNewestClosure`), not the last line.

### Who may reach a web service

Every virtual host that nginx serves with a certificate has an entry in `flake.fleet.webServices` (`lib/web-services.nix`), whose `reach` has no default.
The word covers what nginx serves with a certificate and nothing else: a virtual host without one, or another program's port, is outside it.
`everyone` changes nothing in nginx.
`mesh` makes `flake.modules.nixos.base-web-reach` (`nixos/web-reach.nix`), which every NixOS host imports, write the refusal into the virtual host, ahead of every location; the service's module writes only its locations.

`publicRequests` in the entry lists the requests a `mesh` service answers from everywhere, each a method and a path that must match exactly as the client wrote them, because nginx forwards the client's own spelling of the path.
The service has to authenticate these requests itself.
The merge queue at `mq.scientistexperience.net` has one, `POST /webhook/github`, whose signature gitea-mq checks.

Changing `mesh` to `everyone` publishes the service to the internet; review its sign-in, rate limits and backup first.
`mesh` says which machine connects, not which person: agents, and every process on the server itself, count as inside, so the service keeps its own sign-in.
Only the tincr mesh's prefix is inside; `flake.lib.nginxMetricsLocation` also admits loopback and ZeroTier, on purpose, because it guards scrapes.

The certificate comes by HTTP-01, so the public record exists from the start and port 80 answers the challenge to anyone.
The rest of port 80 sends to `https://`, by nixpkgs' redirect, which gives back only the path that was asked for, unless the service brings a server of its own there, as Rauthy does.
The public record stays unproxied, because behind Cloudflare the server would judge Cloudflare's address instead of the client's.

A `mesh` name resolves to the host's mesh address for members: from the hosts file on NixOS and the Macs, and from the mesh resolvers on a phone.
A dnscrypt-proxy cloaking rule keeps a Mac from also asking for the public IPv4 address.
With the private network off, a phone gets the public address and so the refusal page, and a Mac or NixOS host gets a connection error.
A Mac or NixOS host that has not been activated since the entry was added still resolves the public address, so it meets the refusal although its private network is on; the refusal text says so.
A reload soon after turning the private network on can still be refused, because the browser reuses its connection to the public address until that closes.

The `webReach` obligation (fixtures in `checks.x86_64-linux.web-reach-obligations`) fails a host's machine check when any of these is true:
- a virtual host with a certificate has no entry;
- a mesh service's virtual host lacks the refusal, or nginx the list of who is outside;
- another virtual host that does not refuse strangers proxies to a mesh service's backend.

While a `mesh` service exists, cinnabar's `web-reach-probe` asks each one every minute by its server's public IPv4 and IPv6 addresses and by the mesh, and compares its public record with the server's addresses.
`MeshServiceOpen` posts when a stranger is served or the record names another address, such as a proxy's, and `MeshServiceUnproven` when no answer shows either way; both are rendered only while a `mesh` service exists (`checks.x86_64-linux.web-reach-rules`).

### Resolver reload, mesh hosts, network targets, the nixpkgs cache and omnigraph access

Each of these judges also runs over fixtures and its mutants in its own check on every pull request.
- `flake.lib.resolverReloadObligations` (`darwin/resolver-reload.nix`; check `checks.x86_64-linux.darwin-resolver-reload`): the darwin machine checks require a `touch -h` of each managed `/etc/resolver` file after the `/etc` link loop in the rendered activation script, so that configd rereads the files.
- `flake.lib.meshHostsObligations` (`system/mesh-hosts.nix`; check `checks.x86_64-linux.mesh-hosts-obligations`): every NixOS and darwin machine's hosts entries map every name under `vanixiets.internal` or `.zt`, and every web service's name, to exactly the registry's addresses.
- `flake.lib.networkTargetObligations` (`lib/network-targets.nix`; check `checks.x86_64-linux.network-target-obligations`), on every NixOS and darwin machine check:
  - every network export clan may reach the machine through logs in as its `flake.lib.hosts.<name>.deployUser`, because clan targeting a darwin host as root over the mesh fails;
  - the machine's `clan.core.networking.targetHost` is `flake.lib.hosts.<name>.targetHost`, the single deploy address the fleet deployer probes first, so a sleeping host fails in seconds;
  - no darwin machine sets an inventory `deploy.targetHost`, which would bypass the network peers.
- `flake.lib.cacheNixosOrgObligations` (`lib/cache-nixos-org.nix`; check `checks.x86_64-linux.cache-nixos-org-obligations`): every NixOS and darwin machine's `nix.settings` lists `https://cache.nixos.org` and `lib/caches.nix`'s `cache.nixos.org-1` key, so the host keeps that cache whether or not nixpkgs or nix-darwin also appends it.
- `flake.lib.omnigraphAccess` (`lib/omnigraph-access.nix`; check `checks.x86_64-linux.omnigraph-access-obligations`): on every NixOS and darwin machine declaring an `omnigraph-access` person's token, an attachment of the person owns it and that home reads it as its server target's `file` source; on the instance's server, the person's `extraBearerTokenFiles` entry is that same file.
- `flake.lib.hermesAgentObligations` (`clan/inventory/services/hermes-agent.nix`; check `checks.x86_64-linux.hermes-agent-obligations`): on cinnabar, the units, activation steps, caddy sites and mesh names of hermes-agent all exist when its role sets `enable` to true and none does when it is false; its vars generators are declared either way.
- `flake.lib.loginEnvelope` (`lib/login-envelope.nix`; check `checks.x86_64-linux.login-envelope`): on every NixOS machine, each account's `users.users.<account>.openssh.authorizedKeys.keys` equal, as a set, the lines the registries declare for it, and no key source is configured that the judge cannot read at evaluation (`authorizedKeys.keyFiles`, an `AuthorizedKeysCommand`, an unlisted `AuthorizedKeysFile`).
  On crs58 and on each attached account whose clan user service sets them, the declared lines are the people's login keys.
  For root they are the union of the wheel accounts' lines plus the fleet deployer's target lines, and on cinnabar's `fleet-deployer` the requesters' lines.
  Initrd SSH keys are outside the envelope.
  A key change edits the registry, never this judge.
  The envelope's fingerprints, built with magnetite's system, are the set `SshLoginWithUndeclaredKey` reads.

  sshd on every host reads only the authorized-keys files the repository writes, never an account's `~/.ssh/authorized_keys` (`system/sshd-declared-keys.nix` on NixOS, srvos' darwin profile on the Macs).
  The exception is Gitea's account on magnetite, for which sshd reads only the file Gitea writes (`nixos/gitea.nix`).
  `loginSources` (`lib/commit-signing.nix`), through `commitSigningObligations`, fails a host's machine check on any other key source.
  With these rules the envelope equals what sshd accepts on every NixOS host but Gitea's account.
- `flake.lib.loginKeyFloor` (`lib/login-key-floor.nix`; check `checks.x86_64-linux.login-envelope`): on every fleet deployer target, the evaluated configuration accepts crs58's current login key (`loginKeys.current`), without options, on the account that reaches root (root on NixOS, where `services.openssh.enable` must be true; the primary user with its passwordless sudo rule on a Mac).
  The envelope cannot see a key removed from the registry, because both sides it compares change alike; this rule fails when `current` is null or a host lacks it, and neither a phone key nor `previous` stands in for it.
  To withdraw a compromised `current`, name another key he holds as `current` in the same change, since hosts authorize only declared keys.
  It does not see `current` replaced by a key he does not hold, nor an sshd `Match` block, `AllowUsers` or firewall rule that refuses him.

### Fleet deployer

The fleet deployer's evaluation-time regulators are in the PR lane:
- every NixOS and darwin machine check asserts `flake.lib.fleetDeployer.failures`:
  - an account on the host for its primary user, where it has one;
  - exactly the deployer's declared keys (`keys.ssh.current`, and `keys.ssh.previous` while one is declared) only on targets' deploy accounts;
  - the deployer account and key modes only on cinnabar;
  - on darwin targets, a rollback watcher job declared in launchd's system domain, run as root and not kept alive, since one in the deploy user's domain can neither confirm nor roll back;
- the machine checks module asserts `flake.lib.fleetDeployer.problems` (no disabled or excluded target, no reach outside the role policy);
- `checks.x86_64-linux.fleet-deployer-obligations` runs both judges over fixtures and mutants;
- `checks.x86_64-linux.fleet-deploy-request` runs the forced command's parser and deploys to a fixture target, as a NixOS host and as a Mac, whose commands run against files.
  Its failed confirmation is `unconfirmed` (9) while the target keeps the deployed closure, and `rolled-back` (8) only once it runs its previous closure.
  Each rule on holds, on the watcher and on the start-up system has a program that breaks it, which must fail its case;
- `checks.x86_64-linux.fleet-deploy-watch` runs the rollback watcher against a fixture root, as on NixOS and as the darwin job.
  A confirmed deploy of the running closure ends it promptly, without a rollback or waiting out the activation wait, as does a confirmed change.
  An unconfirmed change rolls back; an unchanged, unconfirmed system ends after the activation wait.
  A rollback returns two things, what the host ran and what it started from, each to what the watcher was armed with, and never makes the first the second;
- `checks.x86_64-linux.sops-correspondence` fails on any secret that names the deployer's user, its sops group or its age key: a deploy uploads nothing, so the deployer reads no secret.

## On-demand VM tests

`nixbot.toml` evaluates `checks`, which nixbot scopes to `checks.x86_64-linux` and `checks.aarch64-darwin`, both required; VM tests live under `vmTests`, which nixbot never runs.
Every pull request evaluates each `vmTests.x86_64-linux` test through `checks.x86_64-linux.vm-test-evaluates-<name>` (`checks/vm-test-evaluates.nix`), a text file of the test's drvPath that builds nothing of the test, so a test that stops evaluating fails the gate.
The gate's failure names the evaluation error.
New VM test modules belong in `vm-tests/` and assign `perSystem.vmTests`, discovered like any other module.
A new runtime test needs its own `testSizes.vmTests` entry and a `testSizes.checks` entry for its `vm-test-evaluates-<name>` check in that module's literal set.

### Where a runtime test runs

A runtime test builds only on a builder advertising the features its derivation requires.
QEMU VM tests need `kvm`, which only Pyrite advertises; systemd-nspawn container tests need `uid-range`, which Magnetite advertises, and Pyrite from its first deploy with the `auto-allocate-uids` settings added on 2026-11-23.
`nix-builders-wiring` holds each Linux builder's settings to what it advertises.

Run a test from a checkout of the intended revision on that host, or from a dispatcher such as Stibnite.
Stibnite routes a kvm test to Pyrite and a container test to whichever of the two is less loaded, Magnetite on a tie for its higher `speedFactor` (nix's `build-remote`).
To keep a container test off the store host, run it on Pyrite with `--builders ''`, without which Pyrite's own daemon dispatches it to Magnetite.
Run it on Pyrite itself, `ssh pyrite.vanixiets.internal nix-build-locked nix build --builders "''" '<source>#vmTests.x86_64-linux.<name>'`, against a source already there.
The outer quotes are for your own shell and the inner ones for Pyrite's: without the outer ones ssh drops the empty argument, and `nix` takes the source for the list of builders.
That source is a checkout on Pyrite, or the store path `nix flake archive --to ssh-ng://pyrite.vanixiets.internal "git+file://$PWD?rev=<commit>"` prints.

`nix build --store ssh-ng://pyrite… --builders ''` from another host does not keep the build on Pyrite: the flag does not reach Pyrite's daemon, which handed such a `fleet-ingress` build to Magnetite (`openspec/changes/declare-test-size-classes/tasks.md` task 1.6).
The commands below are as run in a checkout on the host that builds them, each with `nix-build-locked` in front ("The build lock" above):

```sh
nix build .#vmTests.x86_64-linux.zerotier-mss-clamp-runtime   # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigent-worker-isolation    # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-local-root         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-state-directory-transitions  # Pyrite, kvm
nix build .#vmTests.x86_64-linux.omnigraph-seed               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.kanidm-backup-restore        # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.postgresql-backup-restore    # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.postgresql-backup-restore-prepare-starts-no-dumps  # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.rauthy-backup-restore        # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.rauthy                       # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.rauthy-mesh                  # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.greptimedb-pipeline          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest-flow          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.devloop-ingest-reconcile     # Pyrite or Magnetite, uid-range; enormous, announce first
nix build .#vmTests.x86_64-linux.fleet-ingress                # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.fleet-ingress-outage         # Pyrite or Magnetite, uid-range; enormous, announce first
nix build .#vmTests.x86_64-linux.alert-rule-sql               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.perses-greptimedb            # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.caddy-root-from-vars         # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.web-reach                    # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.gitea-mq-reach               # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.matrix-public-paths          # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.sshd-declared-keys           # Pyrite or Magnetite, uid-range
nix build .#vmTests.x86_64-linux.greptimedb-oom-order         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.tincr-mesh                   # Pyrite, kvm
nix build .#vmTests.x86_64-linux.tincr-mesh-partition         # Pyrite, kvm
nix build .#vmTests.x86_64-linux.fleet-deployer               # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git             # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git-cilium      # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-from-git-stream      # Pyrite, kvm
nix build .#vmTests.x86_64-linux.cluster-local                # Pyrite, kvm
```

`vmTests.aarch64-darwin.*` run on stibnite only, started there by hand ("The Linux builder on stibnite" below).

NixOS advertises `kvm` in `nix.settings.system-features` unconditionally, and the claim is true only on Pyrite: Cinnabar, Electrum, Galena, Magnetite, and Scheelite are cloud VMs without nested virtualisation.
Every NixOS host therefore imports `system/kvm-declaration.nix` and states `declaredKvm.present` explicitly.
Evaluation cannot inspect a machine's device nodes, so the option is an operator declaration, and a wrong one is visible at one line per host instead of inherited silently.
Corrected advertisements take effect only after each machine is activated.

### Size classes

#### Declaring and measuring a class

The test size classes map onto this repository's runners as follows.
A class says what a test may touch or wait on and how long one run may take, after the feature table of Google's test sizes ([Test Sizes](https://testing.googleblog.com/2010/12/test-sizes.html)), adapted here:

| | small | medium | large | enormous |
|---|---|---|---|---|
| one run at most: a check's build, a runtime test's script | 1 minute | 5 minutes | 15 minutes | 60 minutes |
| may wait on the passage of time (a sleep, a scrape, export, flush or retry interval) | no; a tool's own timeout of a few seconds that shows something does not happen (a resolver that does not answer) is not such a wait | yes, within its limit | yes, within its limit | yes, within its limit |
| reaches anything outside the Nix sandbox or the test's own VMs and containers | no | no | no | no |

Behaviour whose point is the passage of time (an outage window, a queue filling at its real rate, a crash loop, the next UTC day) runs only in `fleet-ingress-outage` and `devloop-ingest-reconcile`, held there by the exact case lists of the `declare-test-size-classes` interface.
Each runtime test's timeout is its class limit, which Bazel's advice to set a timeout "as tight as you can without incurring any flakiness" ([test encyclopedia](https://bazel.build/reference/test-encyclopedia)) asks of it.
Where a case's time varies with its own timers, fix that in the test, and do not give the case a looser timeout or a larger class.
nixbot's pull-request gate builds `checks.x86_64-linux` on Magnetite's store and `checks.aarch64-darwin` on Stibnite, both required; small and medium checks belong there, and a large check belongs there only with its reason recorded beside its definition.
nixbot records each attribute's build in the `build_attributes` table of its PostgreSQL database on Magnetite, from builder-slot acquisition to completion, and the dev-loop collection copies those rows into the telemetry store's `devloop` database.
An uncached run in those rows is the measurement a check's class rests on.
VM and container tests run on Pyrite, a container test with `--builders ''`; their class is their test script's time, the driver's `test script finished in`, and the driver and node builds a cold run adds are build cost outside the class.

Each test declares its size class in `testSizes.vmTests` beside its definition (`checks/test-sizes.nix` declares the option and `flake.lib.testSizeLimits`).
`vm-tests/default.nix` passes every test through the test framework's `extend` with `globalTimeout` set to its class limit, and a test with no entry fails evaluation:

| class | limit |
|---|---|
| small | 60 s |
| medium | 300 s |
| large | 900 s |
| enormous | 3,600 s, the driver's default |

It also fails the evaluation of a test that turns off its script's lint or type check, or turns on the debug hook or the SSH backdoor (`flake.lib.vmTestForbiddenOptions`; `checks/vm-test-forbidden-options.nix` shows each option named).

A test script that outlasts its class fails with `timeout reached; test terminating...`, after which the driver releases every VM and container.
The timer covers the test script only; a test with no measured run is declared medium with `measured = false`, so its first run is its measurement.
The `preferences-nix-checks-architecture` skill's `references/test-sizes.md` covers assigning a class, measuring one run, and what to do when a check outgrows its class.
The three `vmTests.aarch64-linux` tests are declared medium with `measured = false`, because the fleet has no aarch64-linux builder.
`flake.lib.enormousTests` lists the enormous x86_64-linux tests, `devloop-ingest-reconcile` and `fleet-ingress-outage`.

Every check on the gated systems declares its class in `testSizes.checks` beside its definition, and a module that generates check names (`packages.nix`, `package-tests.nix`, `home.nix`, `machines.nix`, `devshells.nix`, `containers.nix`, `vm-test-evaluates.nix`) declares a literal set keyed by the generated names.
The class is the median of the nixbot runs that built the check, over 30 days when there are three, otherwise over all its runs.
A check with fewer than three runs is medium with `measured = false`.

The telemetry store's `devloop.ci_attribute` holds nixbot's attribute records with a `project` column, and a query there filters on `project`, because another project's checks share names such as `treefmt` and `gitleaks`.
The builds that count for this flake are those of these repositories:
- the one the servers follow (`flake.lib.fleetConvergence.source`);
- the one nixbot builds (`flake.lib.fleetConvergence.built`, with the prefix its flake puts before the check names);
- those `flake.lib.fleetConvergence.builtBefore` lists, the repositories nixbot built this flake in earlier.

`flake.lib.nixbotBuilds` renders the condition for the alert rules, the Perses views and `just nix classify-ready`.
With one repository in all three, that condition is `project = 'cameronraysmith/vanixiets'`.

For one check, the median is taken over its rows with `status = 'succeeded'`, `NOT cached` and `built`, in the 30 days before the query when there are at least three, otherwise over all its rows when there are at least three.
A check with fewer than three such rows in all is declared `measured = false`.
`built` leaves out the runs in which Nix fetched the check's output from the cache, which nixbot records as uncached successes of a few seconds.
`built` is true when nixbot's log of the attribute (`build_attributes.log_size`) is long enough to hold Nix's announcement of the build.
`cached` leaves out the fetches Nix announces, whose logs are as long.
A fetch that Nix announces and nixbot does not mark `cached` still counts as a build.
The measurement behind a class goes in the commit message that sets it, not in a comment beside the entry.
GreptimeDB's `median` over those rows is exact, so a class computed there equals the one from nixbot's database.

#### The gate

`checks.x86_64-linux.test-size-classes` and `checks.aarch64-darwin.test-size-classes` (`checks/test-size-classes.nix`) fail the gate on a check with no entry, an entry naming no attribute, an enormous check, or a large check with no `reason`.
A new check is therefore not mergeable until its class is declared.
The x86_64-linux `test-size-classes` also fails the gate on a `vmTests` attribute of x86_64-linux or aarch64-linux with no entry, or an entry naming none.
The aarch64-darwin one does the same for `vmTests.aarch64-darwin` and `darwinVmTests.aarch64-darwin`.
The flake publishes `checks` only for the gated systems, `flake.lib.gatedSystems` (`modules/systems.nix`), which nixbot's `evalSystems` and `buildSystems` also read, so there is no `checks.aarch64-linux`.
A new x86_64-linux runtime test therefore needs two entries: its own in `testSizes.vmTests` and one for its `vm-test-evaluates-<name>` check in the literal set of `modules/checks/vm-test-evaluates.nix`.
`test-size-classes` compares attribute names with the literal entries only, so evaluating it forces no check's or test's derivation.
Because it also compares the `vmTests` names of x86_64-linux and aarch64-linux with their entries, `omnigent-worker-isolation.nix` and `zerotier-mss-clamp-runtime.nix` key their tests on `system` rather than on `pkgs`.

#### The alert rules

Two fleet-alert rules of severity `info` judge each check's builds against its declared class, from the `devloop` copy of nixbot's records, over the runs that built it in the 30 whole UTC days before the day they run.
`flake.lib.checkSizes` lists every gated check's class and `measured` by its full attribute path.
The two rules (`nixos/fleet-alert/rules.nix`) render their per-check lists from it:
- `CheckOutgrewItsClass` renders its per-check limits and the IN list its scan filters on, which `checks.x86_64-linux.fleet-alert` pins to one tuple and one IN-list entry per gated check with its class limit;
- `ChecksReadyToClassify` renders an IN list of the checks declared `measured = false` only, `false` when there is none.

Both post at low priority (`info`) to the evaluator's topic; the evaluator sends a windowed rule's query only inside its window, and deletes its instance outside it.

`CheckOutgrewItsClass` evaluates once a day: its daily window opens at 08:30 America/New_York for 5 minutes.
It posts one post per check, naming the conditions the check met: a median over its class limit with at least three runs, or a run over an hour.
The post's value gives the median, slowest run, run count and the class the median gives.
The window's five evaluations post a check once, and a check that stays outgrown is posted again each morning.

`ChecksReadyToClassify` evaluates once a week: its window opens on Mondays at 08:30 America/New_York for 5 minutes.
It returns one row with no labels when any check declared `measured = false` has three runs, so its instance is one fleet-wide post.
The value lists those checks one line each, ordered by attribute, with the declared class, median, run count and the class the median gives.
The list has at most 25 lines and then `and N more`, and an empty list returns no row.
So a Monday whose list is not empty posts once, with one `fired` and one `resolved` row in `devloop.alert_event`, and a list that changes inside the window does not post again.
The next Monday posts again, the same list or a changed one, while a Monday with nothing ready posts nothing and records nothing.
A Monday window the evaluator misses, because it was held or down, posts nothing and records nothing; the list, which the rule computes afresh each time, simply carries to the next Monday.

A post is a reminder to classify, not a fault.
`just nix classify-ready` (`apps/classify-ready.nix`), which reads the store as `obs-query` does, prints a row for every check declared `measured = false` in the working copy.
The row gives the check's run count, its 30-day median, the median of its newest five runs, its slowest run, the class the median gives and the file and line of its `testSizes.checks` entry (`flake.lib.checkSizeDeclarations`).
To apply a row marked ready, set the check's class to the one its median gives and remove `measured = false`.

Because the two rules judge only days before the one they run on, their scans read only flushed rows.
That matters because GreptimeDB 1.2.1 charges each scanned memtable row with its batch's whole key dictionary against the 512 MiB scan memory limit, and applies the field filters only to flushed rows.
On magnetite on 2026-12-05 `CheckOutgrewItsClass`'s query scanned 438,652 rows (the repository's rows in those 30 days were 513,877, of which 31,244 were runs) in about 0.1 s, and it returned 223 checks.
The scan's output counted 28.9 MiB against the scan memory limit, and the largest operator's `peak_mem_used` was 785.9 KiB.
The scan's count grows with the table, about 66 bytes a row.
On 2026-12-19, over the 10 checks then declared `measured = false`, `ChecksReadyToClassify`'s scan output 121 rows and 64.1 KiB, its largest operator's `peak_mem_used` was 200.5 KiB, and it listed one check.

`fleetAlertRules`'s `withdrawn` keeps a rule rendered and tested but out of the evaluator's and promtool's rules; no rule is withdrawn (`checks/fleet-alert.nix`'s `withdrawnClause`).

#### The weekly run

An enormous test never gates a pull request.
The two enormous tests run weekly on Pyrite, and any other run of them is on demand and announced first:
- `fleet-ingress-outage` takes about 28 minutes of script on Pyrite.
  It holds the outage, queue, crash-loop, long-run and Langfuse-timer cases split out of `fleet-ingress`.
- `devloop-ingest-reconcile` took 1,549.93 s of script on Pyrite on 2026-12-02 with the C9 and C10 leg, and 1,490.54 s of script and 1,506 s for the whole build on 2026-11-24 before it had that leg.
  It holds `devloop-reconcile` and its mutant legs, split out of `devloop-ingest`.

Pyrite's `enormous-tests.timer` starts `enormous-tests.service` on Sundays at 03:00 America/New_York (at boot after a missed Sunday).
The service fetches `main` once, evaluates every `vmTests.x86_64-linux` test under the host evaluation lock, builds each with `--builders ''`, the enormous ones first, and writes one result per test into the telemetry store's `devloop.runtime_test_result`.
A failed, timed-out, unevaluated or not run test fails the unit, which posts a failure notice.
Each test's result is one of these:
- `passed`, with the driver's script time;
- `timed_out`, with the class limit;
- `failed`;
- `present`, when the test's output was already built and nothing ran, which is not a run;
- `not_run`.

Every build of the run goes through `nix-build-locked`.
A test whose `testSizes.vmTests` entry has `guestMemoryMiB` starts only when the host has that much memory usable and 3.75 GiB more, which the service checks while it holds the lock.
Usable memory is `MemAvailable` plus the ZFS cache above its minimum.
The figure in `guestMemoryMiB` is the sum the test's VMs are configured with, or a measured peak recorded beside it.
A test without the figure starts unasked.

A test that waited in vain gives `not_run`, with the reason in the column `reason`: too little memory, the lock never free, or memory pressure that did not fall. Each record of a test that was looked at holds what was usable (`available_mib`, `zfs_cache_mib`), and of a test with the figure what it needed (`needed_mib`).
A test looks for memory for about 10 minutes, and each look may wait 10 for the lock or the pressure.
A run that has waited 2 hours in all starts no further test and records the rest as `not_run`, with that wait as their `reason`, so its waits come to 2 hours and 10 minutes at most.
A run still going on Sunday morning may therefore be waiting, and its journal names the test.
The unit's limit of 8 h covers every class limit and these waits.

The failure notice says only that the unit failed; the journal's last line counts the failed and the not run tests.
The notifier posts once and then not again until the unit has succeeded, so a test that is not run week after week shows in `EnormousTestStale`.
What each test last did, and when it last passed: `SELECT test, max(finished_at) AS last_seen, max(CASE WHEN outcome IN ('passed', 'present') THEN finished_at END) AS last_good FROM runtime_test_result GROUP BY test`, in `devloop`.

Deploy magnetite before pyrite when the table gains a column, because an older store keeps a record but drops the columns its ingest pipeline does not name.
A `not_run` from a pyrite that is ahead is then stored without its reason, which only the journal has.

`flake.lib.runtimeTestSizes` gives every x86_64-linux runtime test's class, limit and `guestMemoryMiB`; Pyrite's weekly `enormous-tests.service` (`nixos/enormous-tests.nix`) records it with each result in `devloop.runtime_test_result`.
`checks/enormous-tests.nix` runs the service's script against a stub `nix` and `nix-eval-jobs`.

A runtime test's cost drift and an enormous test's staleness are judged on the weekly run's records, never on one run, by two deployed rules.
`RuntimeTestCostDrift` (severity `info`) posts a test whose script time grows against its own recorded runs or spreads wider than its margin under its class limit.
`RuntimeTestCostDrift` reads a test's `passed` and `timed_out` records, a timed-out one counting as its class limit, and takes the newest 8 within 180 days, judged by the class and limit of the newest.
It posts a test when one of these is true:
- the test has at least 6 such runs, and its newest 3 runs' median exceeds the older runs' by more than a tenth of the limit;
- the test has at least 2 such runs, and its margin under the limit (limit minus median) is smaller than its range.

`EnormousTestStale` (warning) posts an enormous test with no `passed` or `present` record in 8 days, or none at all.
It also posts any other test that the run recorded within 8 days but that has no such record in 15, once its first record is 7 days old.
A darwin clone test's run would be recorded from stibnite (none has run).
Neither rule sees an on-demand `vmTests` run, and a lost record of a non-enormous test goes undetected.
So in a week in which the weekly run does not happen or its records do not reach the store, as when Pyrite is off or off the mesh, only `EnormousTestStale` shows it.
It does so only for the enormous tests, never for all the others at once.

### Mutants

A mutant is a vmTest with its own size class and vm-test-evaluates entry, whose script is `flake.lib.vmTestMutantScript { subtest; failure; } script` (`vm-tests/mutant.nix`).
It passes only when an exception whose message contains `failure` first leaves the named subtest; a pass, any other failure, or a timeout fails it.
Code only the mutant runs is not linted, so it belongs in shell commands the script passes to `succeed`.

### `zerotier-mss-clamp-runtime`

`zerotier-mss-clamp-runtime` requires the `kvm` and `nixos-test` builder features and forces KVM acceleration rather than falling back to TCG.
Without that hardware, requesting it is a build failure, not a passed or silently skipped test.
It stays outside PR gating so operators can run it when a suitable host is available, without PR CI depending on a laptop.
Registering Pyrite as a remote builder does not put it back into PR gating; automatic opportunistic scheduling remains deferred.
It and `zerotier-mss-clamp-runtime-nftables` are small tests: 34.20 s and 29.24 s of script on Pyrite on 2026-12-02.

### `fleet-deployer`

`fleet-deployer`, a medium test on Pyrite (`kvm`), runs the fleet deployer's request path end to end in two QEMU VMs, with a local forge, cache and ntfy and stubs for the commit's evaluation and clan.
What it establishes: the header of `modules/vm-tests/fleet-deployer.nix`, and also:
- a request with a hostile inherited environment (another user's `XDG_RUNTIME_DIR`, no `HOME`, an unwritable `TMPDIR`) still deploys.
  The request command replaces its environment with the account's own: `HOME`, `XDG_RUNTIME_DIR`, `XDG_CACHE_HOME` and `TMPDIR` under `/var/lib/fleet-deployer`, the directories 0700;
- every stub refuses to run without a usable `HOME`, `XDG_RUNTIME_DIR` and `TMPDIR`, as clan and nix need;
- an activation that writes its deploy record and exits 0 without switching ends as unhealthy, because the running system is not the deployed closure.

Its stand-ins and waits are shortened (`lockWait` 15, `settle` 1, a deploy step that ends with its switch unit) and `confirmWindow` stays 20, and it ran 141.82 s of script on Pyrite on 2026-12-02.

It establishes nothing about clan, the forge, niks3, ntfy or darwin.

### `omnigraph-seed`

`omnigraph-seed`, a small test on Pyrite or Magnetite (`uid-range`), runs the omnigraph seed units in one systemd-nspawn container (29.35 s of script on Pyrite on 2026-12-02).
What it establishes: the header of `modules/vm-tests/omnigraph-seed.nix`.

### `omnigraph-local-root` and `omnigraph-state-directory-transitions`

Both are medium tests on Pyrite (`kvm`), each one QEMU VM with a ZFS dataset.
`omnigraph-local-root` (85.23 s of script on Pyrite on 2026-12-02) serves, recovers, backs up and restores a local omnigraph root on the dataset.
`omnigraph-state-directory-transitions` (63.99 s) moves the units' state directory between generations and stores.
What each establishes: the header of its module.
`checks.x86_64-linux.node-exporter-textfile` holds the textfile directory's activation cleanup, which needs no VM.

### `kanidm-backup-restore`

`kanidm-backup-restore`, a medium test on Pyrite or Magnetite (`uid-range`), backs up and restores Kanidm with invented accounts through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container.
It plants four faulty backups and two ways for the encryption to fail.
Its script ran 50.60 s on Pyrite on 2026-12-24, before the encryption was added.
It establishes that:
- the job uploads Kanidm's newest online backup, encrypted, and its version;
- no name in the backup can be read in the snapshot;
- the encrypted backup opens with throwaway keys of the root and recovery keys' kinds, and not with a machine's key;
- the newest snapshot that holds the backup and its version is found after later runs without them;
- a server on the database restored from that snapshot accepts `idm_admin`'s password, and holds a person and a membership added after an older backup, and an OAuth2 client with its secret.

A missing, stale, cut-short or foreign backup must fail the run, leave PostgreSQL's copy uploaded and its time recorded, stop only Kanidm's, and give a restore without `kanidmd`'s line `Restore Success!`.
The test does not establish R2, the real secrets, the nightly timers, whether half an hour suffices to write magnetite's backup, retention, or a sign-in with a passkey.

### `postgresql-backup-restore`

`postgresql-backup-restore`, a small test on Pyrite or Magnetite (`uid-range`), backs up and restores PostgreSQL through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container (21.57 s of script on Pyrite on 2026-12-03).
`postgresql-backup-restore-prepare-starts-no-dumps` runs the same script on the job with no prepare step and passes only when "sentinel missing" is the first failure, in the subtest "the restored data equals the recorded data" (20.71 s on Pyrite on 2026-12-03).
What it establishes: the header of `modules/vm-tests/postgresql-backup-restore.nix`.

### `rauthy`

`rauthy`, a large test on Pyrite or Magnetite (`uid-range`), runs one instance of `flake.modules.nixos.rauthy` with apps, an OpenID provider, a mail server and people who use a headless Chromium with virtual passkeys, in three systemd-nspawn containers.

The package is pinned ahead of nixpkgs.
Renovate opens no pull request for it until a person approves the update on its dashboard: at once when a release closes a security fault or repairs something we need, otherwise once a month, because each costs a long build.
No update of it merges by itself.
When nixpkgs has 0.38.5 or later, `pkgs/by-name/rauthy/` and its rule in `.github/renovate.json` go.
Run the test on every new version before the deploy: it alone shows that Rauthy still refuses every password and that `rauthy-<name> link` still understands the database.
What the test does not show is listed in D13 of `openspec/changes/add-rauthy-sign-in-server/design.md`.
What it establishes: the header of `modules/vm-tests/rauthy.nix`.

`rauthy-mesh`, a medium test beside it, covers an instance at a name with reach `mesh`, as magnetite's is; its header says what it establishes.
Run it before merging a change to the virtual hosts in `services/rauthy/nixos.nix` or to `nixos/web-reach.nix`.

`rauthy-<name> link`, `restore` and `forbid-passwords` each write a line under `rauthy_used_<name>` and send a mail to the account's owner or the administrators, after a restore to those from before it too.
`link` for an account without a valid link leaves no line.
The lines stay on the host; anybody there can add one under the tag, and only root can remove one.
`link` refuses without a terminal, and the others then name accounts by number only, because an agent's commands and their output go into the telemetry.
That guards against accident only: a pseudo-terminal gets past it.
The unit reads the password policy only when it starts: a policy changed on a running server is found at the next start, which can be weeks away.

### `rauthy-backup-restore`

`rauthy-backup-restore`, a medium test on Pyrite or Magnetite (`uid-range`), backs up two Rauthy servers with invented accounts through `flake.modules.nixos.postgresql-backup` in one systemd-nspawn container.
It plants eight faults in one server's copy or its list of deletions, and restores that server onto an emptied directory from the job's own snapshot.
It establishes that:
- a bad copy is left out alone;
- a copy whose list is missing or old is uploaded all the same;
- no name of an account can be read in the snapshot without the key;
- a bad copy, and a list that is missing or old, each fail the run with the server's name and stop only that server's recorded time;
- the restored server has its former account, signing keys and list of deletions.

The uploaded copy opens with each of three keys and not with a machine's.
These are throwaway keys, two of the YubiKey root keys' kind in software, so the test does not establish that the real ones open a copy.
Nor does it establish R2, the real secrets, the nightly timers, or a sign-in with a passkey after the restore, which `rauthy` shows.

### `sshd-declared-keys`

`sshd-declared-keys` (small) runs sshd under `base-sshd-declared-keys` and Gitea's exception `gitea-sshd-keys` in one systemd-nspawn container (`uid-range`), checking `sshd -T` and real logins over loopback (4.26 s of script on Pyrite on 2026-12-21); `sshd-declared-keys-without-base-part` and `sshd-declared-keys-without-gitea-block` each leave one part out.
What it establishes: the header of `modules/vm-tests/sshd-declared-keys.nix`.

### `omnigent-worker-isolation`

`omnigent-worker-isolation`, a small test on Pyrite (`kvm`), runs the Omnigent worker guards no evaluation-time check can reach.
What it establishes: the header of `modules/vm-tests/omnigent-worker-isolation.nix`.

It is not a sandbox and establishes nothing about confining hostile code inside a worker account.
It stubs `ExecStart`, declares no credentials and has no Darwin node type, so it is no evidence about the Omnigent client, the Clan-vars-to-sops delivery path, Stibnite or any Darwin host.
It runs only when a KVM-capable builder is reachable, so it is on-demand evidence and must not be described as coverage.
`checks.x86_64-linux.omnigent-worker-linux` remains the fleet-wide regulator for the precondition script's own behaviour.
It ran 42.67 s of script on Pyrite on 2026-12-02, with the effective UMask and NoNewPrivs checks and the Incus admin socket's root control.

### `shared-reference-tree`

`shared-reference-tree` and `shared-reference-tree-migration`, small tests on Pyrite (`kvm`), each boot one QEMU VM with the shared ghq reference tree.
What they establish: the header of `modules/vm-tests/shared-reference-tree.nix`.
`shared-reference-tree` ran 40.10 s of script on Pyrite on 2026-12-02.
Its mutants `shared-reference-tree-group-writable` and `shared-reference-tree-broken-control` each pass only when the access script fails in the subtest that judges what they break, with the message that subtest's assertion gives.
They passed in this way on 2026-12-02, after 33.01 s and 32.24 s of script.

### `greptimedb-pipeline`

`greptimedb-pipeline`, a medium test on Pyrite or Magnetite (`uid-range`), runs the telemetry store and both collector roles in one systemd-nspawn container, with Magnetite's databases, TTLs and `greptimedb-users` credentials.
It is medium because its store-restart leg waits on the fleet exporter's retry, which the test sets to one second.
That leg first waits for the exporter's failed send while the store is down.
The test's script ran 20.16 s on Pyrite on 2026-12-03, against 23.14 s on 2026-12-02 at the production retry interval.
What it establishes: the header of `modules/vm-tests/greptimedb-pipeline.nix`.
It uses local `File` storage, so it establishes nothing about R2; a container shares the build host's kernel, so it establishes nothing about OOM behaviour.

### `devloop-ingest`, `devloop-ingest-flow` and `devloop-ingest-reconcile`

All three run in one systemd-nspawn container on Pyrite or Magnetite (`uid-range`), each case inside a subtest of its name.
It holds PostgreSQL with the nixbot input's migrations and fixture rows, the telemetry store with its schema job, the collector with the dev-loop logs path, a stub `gitea-mq.service` printing fixture batch lines, and `devloop-reconcile`.

`devloop-ingest` runs the collection-path and alert-rule cases, a medium run.
The times of its script:
- 247.33 s, and 264 s for the whole build, on Pyrite on 2026-11-24, with `sizeRule` and `runtimeRules`;
- 266.11 s on 2026-11-30, 89% of its limit;
- 257.16 s on 2026-12-02 with the queue lines and the alert transition file;
- 265.77 s on 2026-12-03 with its cases as subtests, against 267.87 s on 2026-12-02 before them;
- 264.93 s on 2026-12-05 with `convergenceRule`, which took 6.37 s;
- 247.64 s later that day without `sizeRule`, whose case moved to `alert-rule-sql`;
- 260.23 s on 2026-12-23 with `releaseRecord`.

The script of `devloop-ingest` stands close to its 300 s limit (266.01 s on 2026-12-24), so a further case goes into another test.

`devloop-ingest-reconcile` runs `firstStart`, its readiness precondition, then `reconcile`, an enormous run.
Its script took 1,549.93 s on Pyrite on 2026-12-02 with the C9 and C10 leg.
On 2026-11-24, before it had that leg, the script took 1,490.54 s and the whole build 1,506 s.
`reconcile` starts about 15 s into the script.
It runs clauses C1 to C8 within one UTC day, waiting for the next day when fewer than 27 minutes remain.
It then runs the C9 and C10 leg within one UTC day, waiting for the next day when fewer than 7 minutes remain.
On 2026-12-02 clauses C1 to C8 took about 1,505 s from the case's start, and the C9 and C10 leg 24.86 s.

`devloop-ingest-flow` runs `firstStart`, `mqEvents`, `alertEvents`, `ciBuildProject` and `flowQueries`, the change-flow view's queries over rows the collector wrote.
It is a medium run because its cases wait on the receivers' polls.
Its script took 26.39 s on Pyrite on 2026-12-02.
On 2026-12-03, with its cases as subtests and the journal vacuumed by size, it took 27.00 s, against 29.15 s on 2026-12-02 before these changes.

What the three tests establish: the header of `modules/vm-tests/devloop-ingest.nix`, and also that:
- no table has a `body` column;
- rows re-read on three polls are stored once;
- each `devloop-reconcile` clause fails on its mutant and passes on the fixture day;
- `PullRequestQueueWaitBurn`'s query returns a row only for its firing fixture;
- `IetsEvaluationUnhealthy`'s query returns a row for each killed or crashed iets evaluation record and none for a clean one;
- runtime-test result lines written to the weekly run's file reach `runtime_test_result`, and `RuntimeTestCostDrift` and `EnormousTestStale` return exactly their firing fixtures;
- `ConvergenceBehind`'s query, rendered over fixture hosts, returns exactly the host behind its target, the laptop behind after a day of reporting and the host whose hold a release named;
- the same query returns no row with nothing released, with later builds that no release contains, or when rendered with nothing enrolled;
- the same query counts as builds of `main` those of merge-queue batches, and not a pull request's, another branch's, another project's or a cancelled one;
- the releases on a fixture `deploy` reach `release` once each and its unsigned head does not, and `DeployHeadUnverified` returns that head until a release is the head;
- the three documented questions return their fixture answers.

They use fixture nixbot rows and a stub gitea-mq, so the backfill's size, the widest `finished_at` tie and a change in gitea-mq's real messages are observed only on magnetite, at deployment and by `devloop-reconcile`.
A container shares the build host's kernel, so they establish nothing about memory limits.
`devloop-ingest`'s activation case runs the activation script of an `extendModules` variant of the container's system, because the container's systems carry no `switch-to-configuration`, and prints a `limitation:` line.

Run `devloop-ingest` before merging any change to the dev-loop receivers, pipelines, allow-list or reconcile, to the GreptimeDB package or its version, or to the SQL of these rules in `modules/nixos/fleet-alert/rules.nix`: `PullRequestQueueWaitBurn`, `IetsEvaluationUnhealthy`, `RuntimeTestCostDrift`, `EnormousTestStale`, `ConvergenceBehind`.
Only its `burnRule`, `ietsHealthRule`, `runtimeRules` and `convergenceRule` cases run that SQL on a real store.
After a run notice, run `devloop-ingest-reconcile` before merging any change to the receivers, pipelines or reconcile; for the reconcile, build `checks.x86_64-linux.devloop-reconcile` before either test.
Name each log in the pull request.

### `fleet-ingress`

`fleet-ingress` runs in one systemd-nspawn container: the telemetry store, a collector of both roles with its `otlp/mesh` receiver on loopback, and Electrum's evaluated non-ingress collector exporting to it over mutual TLS with throwaway certificates.
`fleet-ingress` is the test to run for a change to what the collectors filter, route or store.
`fleet-ingress` is a medium run, each case inside a subtest of its name.
The times of its script:
- 163.04 s on Pyrite on 2026-12-21 with the rule half of `loginRecord`, which then took 9.81 s;
- 146.93 s earlier that day with `loginRecord`'s record half alone, which took 7.01 s;
- 154.70 s on 2026-12-03 before that case, with its waits polling each second and its fixed sleeps removed, against 204.71 s on 2026-12-02 with the old waits and sleeps.

`fleet-ingress-outage` is the enormous run of the outage, queue, crash-loop, long-run and Langfuse-timer cases.
It measured 1,660.34 s of script and 1,676 s whole on Pyrite on 2026-11-24.
On 2026-12-03, with its cases as subtests, it measured 1,588.96 s of script (langfuse 176.91 s, backPressure 399.96 s, lossControls 275.68 s, crashLoop 395.92 s, longRun 286.73 s, absentClientCa 41.92 s).

The telemetry reads of both tests fail when a collector's endpoint does not answer, so a stopped collector never reads as an empty queue or as no failed send.
Together the two tests establish that:
- the receiver refuses a client without a certificate, with a rogue CA's certificate or at TLS 1.2;
- metrics and deploy records cross the ingress into the store;
- logins to a real sshd in the container with an Ed25519, an RSA and an ECDSA key made in the test reach `devloop.login_event` exactly once through each collector, the ingress host's own and Electrum's;
- each of these rows has the key type and fingerprint `ssh-keygen -l` prints, the client's address and port, the `sshd-session` process that logged the line, and the store's `received_at` not before `ts`;
- `SshLoginWithUndeclaredKey`, as magnetite renders it, returns exactly the ECDSA login on each host when the declared set holds the Ed25519 and RSA keys;
- the same rule returns nothing when the set holds the ECDSA key too, and the Ed25519 login as well as the ECDSA one when the set holds the RSA key alone;
- back-pressure from a stopped store or a refusing limiter fills the agent's queue without loss;
- each envelope clause fails on its negative control when run as its unit;
- each budget fixture fails its clause on the ingress host's unit.

The container's loopback stands in for Magnetite's ZeroTier address, and the test generates its own certificates.
It therefore establishes nothing about the real address, the `zt+` firewall opening, the deployed certificates or the refusal over the mesh, which are observed at deployment.

`fleet-ingress-login-fingerprint-uncaptured`, a medium test not yet measured as a class, runs `loginRecord` alone with Electrum's `journald/sshd-login` operators missing the fingerprint capture.
It passes only when `loginRecord` fails on Electrum's rows.
The test's script ran 15.94 s on Pyrite on 2026-12-21, and 17.65 s later that day with `loginRecord`'s rule half, which it does not reach.

### `caddy-root-from-vars`

`caddy-root-from-vars` runs three systemd-nspawn containers and a client.
`restored` is a caddy importing `flake.modules.nixos.caddy-local-root` with a root and key made in the test and empty storage; `minting` is the same caddy without the module.
Given the test root, the client's curl gets 200 from `restored`, whose served intermediate verifies against that root and whose storage never holds `root.crt`.
It gets exit 60 from `minting`, which mints a root of its own where the probe of `restored`'s storage looks.
It is a small test: 8.27 s of script on Pyrite on 2026-12-02.

It uses a test root, so it establishes nothing about cinnabar's deployed vars, their sops delivery or the root caddy serves on `ntfy.zt`.
Those are covered by cinnabar's build-time check, its deploy and `caddy-root-check`.

### `web-reach`

`web-reach`, a medium test, runs three systemd-nspawn containers: nginx with `flake.modules.nixos.base-web-reach` and an invented mesh service beside an open one, a mesh member and a stranger.
It establishes that the member gets the service, and that the stranger gets the refusal:
- by every address of the server;
- at locations that answer or allow by themselves;
- for the right name sent on a connection opened for another name;
- with a forged `X-Forwarded-For`;
- on an open service's HTTP/2 connection.

The ACME challenge on port 80 stays open to the stranger, and a connection he sends on the public side with a source address from the mesh's range gets no answer.
The test also establishes that `web-reach-probe` tells the refusing service from the open one and finds a public record that names another server.
Run it before merging a change to `nixos/web-reach.nix`, to `pkgs/by-name/web-reach-probe`, or to how nixpkgs renders nginx virtual hosts.
It stands a second VLAN in for the mesh, so it establishes nothing about tincr, real certificates, or how a Mac or a phone resolves the name.

### `gitea-mq-reach`

`gitea-mq-reach`, a medium test not yet measured, runs three systemd-nspawn containers: nginx with `flake.modules.nixos.base-web-reach` in front of the real gitea-mq as `flake.modules.nixos.gitea-mq` configures it, a mesh member and an outsider.
It establishes that:
- the outsider gets the refusal for every page and every other spelling of the webhook's path, without a connection to gitea-mq;
- the outsider's `POST /webhook/github` reaches gitea-mq, which answers 401 unless the signature is right;
- the member gets the page;
- `/metrics` answers at the loopback listener only.

The requests that must get the refusal also go to three weakened copies of it, and the test fails unless they get through there.
Run it before merging a change to `nixos/gitea-mq.nix` or `nixos/web-reach.nix`, or a new gitea-mq.
It reaches no GitHub, so it establishes nothing about real deliveries.

### `alert-rule-sql`

`alert-rule-sql`, a small test on Pyrite or Magnetite (`uid-range`), runs the telemetry store from `flake.modules.nixos.greptimedb` in one systemd-nspawn container with the devloop tables its rules read, and answers fleet-alert rules' SQL over fixture rows as the read-only `regulator` account.
What it establishes: the header of `modules/vm-tests/alert-rule-sql.nix`.
Run it before merging a change to any SQL alert rule, to `SecretValueEndsSoon` or `SecretValueEnded`, which it runs as PromQL over constants, or to the GreptimeDB package or its version.
It takes every SQL rule from the rule table by its `language`, and fails one whose plan lets this store version return a group in several rows, each with part of its count.
It checks the answers of `CheckOutgrewItsClass`, `ChecksReadyToClassify`, `ConvergenceHeldOrWaiting`, `ConvergenceWaitingForKey`, `ReleaseAwaited`, `DeployHeadUnverified`, `SshLoginWithUndeclaredKey`, `ConvergenceBehind` when its target has no stored build, `SshLoginRecordSilent` and `MergeQueueDeaf`; the other SQL rules' answers are checked by `devloop-ingest`, so run that too for a change to one of those.
Its script takes 9 to 14 s on Pyrite.

### `tuwunel-server-name-guard`

`tuwunel-server-name-guard`, a small test on Pyrite or Magnetite (`uid-range`), runs tuwunel with cinnabar's server name and state directory in one systemd-nspawn container, behind the guard unit `flake.modules.nixos.tuwunel-server-name-guard` that cinnabar imports.
What it establishes: the header of `modules/vm-tests/tuwunel-server-name-guard.nix`.
Its script ran 11.64 s on Pyrite on 2026-12-02, and 23.81 s in a QEMU VM on 2026-11-24.

### `perses-greptimedb`

`perses-greptimedb`, a small test, runs in one systemd-nspawn container, with native login in place of Kanidm.
The times of its script:
- 22.17 s on Pyrite on 2026-12-02, with the change-flow expectation case and its mutants;
- 24.38 s the same day with the write refusals held to 405 after a 200 read of the same path, against 26.92 s for the run before;
- 23.96 s on 2026-12-23 with the fleet-convergence case and its mutants.

The container holds the telemetry store with Magnetite's databases, devloop tables and store accounts, Perses from `flake.modules.nixos.perses`, and nginx with the module's vhost on plain HTTP.
What it establishes: the header of `modules/vm-tests/perses-greptimedb.nix`; the refusal of a request without a session is a 401.
It establishes nothing about Kanidm's refusal or admission, TLS and ACME, R2 storage, OOM behaviour, or what a chart renders.
Run it on Magnetite before merging any change to `modules/nixos/perses.nix`, its resources or `perses-bin`, and name its log in the pull request.

### `tincr-mesh-partition`

`tincr-mesh-partition`, a small test on Pyrite (`kvm`), runs four QEMU VMs on one VLAN and crashes both mesh resolvers.
What it establishes: the header of `modules/vm-tests/tincr-mesh-partition.nix`.
Its script ran 42.48 s on Pyrite on 2026-12-02.
`tincr-mesh-partition-no-mesh-hosts`, a medium test, runs the same script on peers without `mesh-hosts` and passes only when the last subtest finds no address, which it did after 58.07 s of script on 2026-12-02, its name lookups waiting out the crashed resolvers.

### `greptimedb-oom-order`

`greptimedb-oom-order`, a small test on Pyrite (`kvm`), runs one QEMU VM in which three equally growing consumers exhaust memory: behind the real `nix-eval-jobs` lock wrapper, inside `greptimedb.service`'s cgroup, and a collector stand-in.
Its script took 25.36 s on Pyrite on 2026-11-24, and 21.64 s on 2026-12-02 with the evaluator's `oom_score_adj` taken from `flake.lib.nixEvalLockOomScoreAdj`, against 21.58 s for the same day's run before.
What it establishes: the header of `modules/vm-tests/greptimedb-oom-order.nix`.
The collector's own unit is not the third consumer, because its `MemoryMax` of 512M makes a consumer inside its cgroup die to the cgroup's own OOM first.
The VM has no swap, unlike Magnetite's zram.

### `tincr-mesh`

`tincr-mesh`, a medium test on Pyrite (`kvm`), runs the clan `tincr` service on seven QEMU VMs, two of its members behind separate NAT gateways.
What it establishes: the header of `modules/vm-tests/tincr-mesh.nix`.
Its script ran 47.85 s and 55.96 s on Pyrite on 2026-12-02, most of it the boot, and 267.74 and 269.94 s on 2026-11-18, before it asked tincd to retry once the gateways route.
`checks.x86_64-linux.tincr-invitation-hooks` runs the invitation hooks cinnabar installs and compares the address each grants with `flake.lib.mesh.addressOf`.

### `cluster-from-git`, `cluster-from-git-cilium`, `cluster-from-git-stream` and `cluster-local`

`cluster-from-git`, a large test on Pyrite (`kvm`), boots three NixOS VMs with k3s, one server and two agents, 5 GB of memory together, and lets Flux take everything after itself from a Git branch.
What it establishes, and what only stands in for a real cluster: the header of `modules/clusters/from-git/tests/default.nix`; what it is cited for: `openspec/changes/k3s-nixos-vm-tests`.
Its script ran 536.70 s on Pyrite on 2026-12-24.

`cluster-from-git-cilium`, also large, is the same cluster with Cilium in the place of k3s's own network and of kube-proxy; commits add and change a network policy that refuses one of two clients.
It does not repeat the change of version or the missing path.
Its server has 3 GB of memory instead of 2, so its VMs take 6 GB together.
Its script ran 524.70 s and 524.39 s on Pyrite on 2026-12-24.

`cluster-from-git-stream`, also large, is the cluster with Cilium again, with a program that holds streams of server-sent events open.
A commit replaces the program's pod.
A client that names the last event it saw when it connects again misses none, while one that does not loses some.
The event log is a file on the server node, in the place of a database that both pods can read; the test's other limits: the header of `modules/clusters/from-git/tests/stream.nix`.
Its script ran 529.98 s on Pyrite on 2026-12-24.

`cluster-local`, also large, is another cluster, `modules/clusters/local/`: a server and one agent with Cilium, the Gateway API, cert-manager, step-ca and, behind a gateway, GreptimeDB and a page that shows what Flux reconciles, everything after the network and Flux from Git.
Every part passes its Chainsaw test.
A third machine that is no node gets both pages over HTTPS, checked against the root certificate, and gets no Secret, ConfigMap, log or action from Flux's page.
The Flux Operator puts back a flag taken from Flux, and its FluxInstance cannot be deleted.
Then a commit updates GreptimeDB on the one agent.
The test's stand-ins: the header of `modules/clusters/local/tests/default.nix`.
Its script ran 511.13 s on Pyrite on 2026-12-24, before Flux's page was added.

Flux's page, `https://flux.<domain>/` (`modules/kubernetes/flux-page.nix`), has no sign-in: whoever reaches the gateway sees Flux's objects, the nodes and the specifications of pods and workloads, though no content of a Secret or ConfigMap.
A cluster whose gateway others reach needs a sign-in in front of the page first.

In every cluster k3s installs the Flux Operator, and the operator installs Flux from one FluxInstance (`modules/kubernetes/flux.nix`).
Why so, and what the operator may do: `docs/notes/development/kubernetes/decisions/ADR-008-reconciler-and-artifact-transport.md`, D8.2.
To remove a cluster's FluxInstance and keep its Flux, first run `kubectl annotate fluxinstance -n flux-system flux fluxcd.controlplane.io/reconcile=disabled`; without that the cluster refuses.

Give no controller or person `list` on Secrets "for the names only": it shows the contents.
Even a tool that hides `data` shows the annotation `objectset.rio.cattle.io/applied`, in which k3s keeps the first 64 characters of every value of a Secret from its own files.
`sops-age` is one such Secret.

To move Flux, change `version` in `modules/kubernetes/flux.nix` and the tags and digests of its three images in `modules/kubernetes/images.json`, which `config/data/flux-images/v<version>/upstream-alpine.yaml` of the operator's source lists.
A version that the operator's release does not hold needs a newer operator first: its image in the same file and `nix run .#realize-pin -- flux-web-ui <version>`, both at the same version.
Take `hashes` out of every image changed, and `nix run .#regenerate-nixkube` fills them in again.
The build fails when the images, the versions or the operator's release do not match.
A running cluster gets the change with its nodes' configuration, the agents before the server, because the image has to be there first; the operator then replaces Flux's controllers one by one.
It refuses to go back to a lower minor version.

`checks.x86_64-linux.package-cluster-<name>-files` renders every manifest of a cluster on the gate, those of its repository and those that k3s applies itself.
It fails unless the API server of the cluster's own k3s, started in the build without a node, accepts each object as a dry run (`modules/clusters/judge-objects.sh`).
The Flux Operator runs there too and makes what it would make in the cluster.
The images of what it makes have to be pinned ones, and each patch of the FluxInstance has to have taken effect there.
The check does not see the operator's health checks, its later corrections or what Flux's controllers do.

The cluster's other objects are judged one by one.
The check refuses:
- unknown fields, wrong types, and kinds and namespaces that nothing in the cluster creates;
- selectors that miss their labels, and mounts of undeclared volumes;
- a Service whose port no container behind it declares, unless the workload behind it declares no port at all and the Service gives a number, as GreptimeDB's does;
- an object that appears twice in one unit;
- a file that ends in neither `.yaml` nor `.yml`, which nothing would judge.

The check does not see a cluster's encrypted Secrets, which are not in the package, nor whether an object names a Secret or a ConfigMap that exists; whether the parts work together only the runtime tests show.

What healthy means for a part is written as a Chainsaw test in `modules/kubernetes/tests/<part>/`; the runtime tests run them, and `chainsaw test modules/kubernetes/tests` runs the same against the cluster of the current kubeconfig, which it only reads.

All four cluster tests also exist as `vmTests.aarch64-darwin.<name>`, whose machines are aarch64-linux and whose driver runs QEMU on the Mac; building one needs an aarch64-linux builder.
`cluster-local` ran 252.08 s and 236.97 s there on 2026-12-24, on a Mac with 18 cores and little else running; no check on the gate evaluates them.
How to run them at a desk: §Clusters on the computer one sits at.

To move nixkube, run `nix run .#regenerate-nixkube -- <commit>`, which writes `nixkube.yaml` and nixkube's entries in `modules/kubernetes/images.json`, each with one hash per processor; without a commit it writes them again from the one they came from.
No check and no test compares them with nixkube's source: only a run of that command without a commit that changes neither file shows that they are what the commit gives.
A pull request that moves nixkube names the log of such a run.

### Clusters on the computer one sits at

`just cluster test <name>` runs `cluster-<name>` for this computer, `aarch64-darwin` on a Mac and `x86_64-linux` on Linux with `kvm`, where it waits for the build lock if the host has one. `<name>` is `local`, `from-git`, `from-git-cilium` or `from-git-stream`. It shows the cases as they pass, keeps the whole output under `logs/cluster/`, and runs a test that has passed with the same inputs only when given `--again`.
On a Mac the driver runs with the priority of an ordinary program instead of nix-daemon's Background class. With every core of an 18-core Mac kept busy by ordinary programs on 2026-12-24, `cluster-local` reached its 900 s limit before Flux had started without this, and passed in 458 s with it.

`just cluster up <name>` starts the same machines and leaves them running until Ctrl-C, which removes them and all they stored. It prints a kubeconfig, an ssh command for a shell on the server and, for `local`, the pages' addresses, such as `https://greptimedb.127.0.0.1.sslip.io:8443/dashboard/`, which any browser on that computer opens. sslip.io answers with the address in the name, 127.0.0.1, whose port 8443 leads to the gateway; the port is open to that computer only. A browser warns about the certificate, because the cluster makes its own root at each start.
What `up` changes in the machines stands under the test's `interactive` options (`modules/clusters/visit.nix`, `modules/clusters/local/tests/default.nix`), so the test itself stays as it is.

## People's Macs

No live step with system-level effects runs on a person's Mac (stibnite, argentum, rosegold, and the MacBook that takes the reserved name blackphos) without the repository owner's explicit go for that step.
A task whose verification is such a step cites that go.
A system-level effect is one that reaches beyond the acting account's own home, preferences and keychain: another account, privacy grants, the system's accounts and groups, launchd's system domain, `/etc`, or the boot.
A passing darwin clone test (the next section) may stand in for that go once clone tests exist and one covers the step; today none does.

## On-demand darwin clone tests

A darwin clone test runs in a disposable macOS virtual machine on stibnite, cloned from a suspended base and deleted after the run.
Tests are declared as `darwinVmTests.aarch64-darwin.<name>` (`vm-tests/darwin/default.nix`): a reduced nix-darwin configuration of the fleet's modules with fixtures, a script, mutants the script must fail, and the packages a passing run records.
None is declared: `darwinVmTests.aarch64-darwin` is empty, no clone test has run, and the records root holds no `passed/` directory.
What exists is the framework: the runner, the guest agent `pkgs/by-name/tart-guest-agent`, the driver check `checks.aarch64-darwin.darwin-vm-test-driver`, the evaluation gate `modules/checks/darwin-vm-test-evaluates.nix`, and the baked base `vanixiets-darwin-base` on stibnite.
The runner is `apps.aarch64-darwin.darwin-vm-test` (`pkgs/by-name/darwin-vm-test`), a Python program over nixpkgs' test driver whose `TartMachine` runs each command as root through `tart exec`; it uses Tart 2.42.0, the nixpkgs pin's package on that release, by store path.

```sh
just host darwin-vm-test-bake                        # the base, once and after it goes stale
just host darwin-vm-test <name>                      # one test
just host darwin-vm-test <name> --mutant <mutant>    # one of its mutants
```

The app runs only on stibnite, as its deploy account, and refuses while another macOS guest runs under Tart: Apple's licence allows two, and the second stays free.

### The base

The base, `vanixiets-darwin-base` in `~/.tart`, is made from Cirrus's `macos-tahoe-vanilla` image, macOS 26.6.2 past setup with System Integrity Protection on, pulled from `ghcr.io/cirruslabs/macos-tahoe-vanilla` by its pinned digest (`flake.lib.darwinVmTestBase`, `vm-tests/darwin/base.nix`); if Cirrus removes that digest, a newer one is pinned and the base baked again.

The bake (`just host darwin-vm-test-bake`) does this:
- it adds the Tart guest agent built from source (`pkgs/by-name/tart-guest-agent`) as a root daemon serving `tart exec` before any login;
- it adds the fleet's Nix installed by hand from stibnite's store, a key the run cache signs with, and a seeded store;
- it turns Gatekeeper on and network time off;
- it removes the image's automatic login as `admin`, so a clone boots with no one logged in;
- it suspends the VM.

The bake installs no nix-darwin.

A command the guest agent runs has no Full Disk Access, so macOS denies it some writes, `/etc/fstab` among them.
The bake therefore gives `admin` a guest-local ssh key and runs such a step as `/usr/bin/ssh admin@localhost 'sudo -n …'` through `tart exec`, on the guest's own loopback.
For this, Remote Login stays on in the base, with sshd taking keys only.

The system's APFS container keeps the image's size, about 44 GB: macOS refuses to delete the recovery container that follows it while System Integrity Protection is on, and the image's free space lies after the recovery container.
The Nix store gets that free space as an APFS container of its own, mounted at `/nix`, once the bake has repaired the partition map that enlarging the disk leaves too small.
The bake refuses any disk layout other than the source image's.
It fails when the store's container comes out more than 1 GB short of the free space or of what the bake added to the disk.
The homes, `/var` and the guest's temporary files stay on the system container, so a test that writes there has its free space, which the manifest records.

The bake writes a manifest beside the base, in `~/.tart/vanixiets-darwin-base/`, holding the base's MAC address, the store container's size and the system container's free space among the rest.
A run refuses the base when its digest, agent or Nix differs from the revision's, when `tart list` shows no base, or when the base's MAC differs from the manifest's.

Each run resumes a clone rather than booting it and sets the guest's clock from stibnite's.
It moves the test configuration's closure into the guest from a harmonia cache bound to the clone's gateway, or through `tart exec` when the guest cannot fetch the cache within 10 seconds.
A Local Network prompt on stibnite is never answered.

The bake runs from Terminal.app on stibnite or over ssh into stibnite.
The reason is its first contact with the guest, which runs Apple's `ssh`: started from an agent's session or another terminal app, that `ssh` raises the Local Network prompt, and that prompt is never answered.

The manifest refusal and the closure transfer pass their driver cases but have not yet run against a clone.

### Records

Records live under the records root `/Users/Shared/vanixiets` (`devloopCollection.darwinVmTestRecordsRoot`), which belongs to stibnite's deploy account with mode 0755; the app refuses to run when it belongs to another account or is writable by others.
Every run appends one row in `devloop.runtime_test_result`'s shape to the root's `darwin-vm-test/runtime-test-result.jsonl` (`devloopCollection.darwinRuntimeTestResultFile`), which stibnite's collector ships into that table beside pyrite's weekly results.
A run whose every assertion passed, and that ran no mutant, also writes the root's `darwin-vm-test/passed/<test>/<output-hash>.json` for the configuration's toplevel and for each exercised package, holding the base's manifest and the closure path taken.
No run has written either file yet.
`apps.test-account-reset` (`pkgs/by-name/test-account-reset-gate`) runs the reset only when such a record of the clone test `darwin-test-account-reset`, owned by that account, names its exact output and the outcome `passed`; that test is not defined, so the app refuses every run.

### Classes and the sandbox exception

Each test declares its class in `testSizes.darwinVmTests` beside its definition; a test with no entry fails evaluation, and `checks.aarch64-darwin.test-size-classes` compares the names with the entries.
A test is declared medium with `measured = false` when added and set from its first run.
The app arms a timer at the class limit when the clone resumes, with the closure transfer and any restart inside it; when it fires, the run ends `timed_out` and the clone is deleted.
A clone test reaches outside any build sandbox, to Tart and Virtualization.framework, a harmonia listener and stibnite's clock.
For that reason it is an exception to the rule that a runtime test is a derivation, and is an app rather than a check.

Every pull request evaluates each test, its mutants and its exercised packages through `checks.aarch64-darwin.darwin-vm-test-evaluates-<name>`, of which there is none while no test is declared, and `checks.aarch64-darwin.darwin-vm-test-driver` compiles every script and runs `TartMachine` against a stub `tart`.
A new clone test needs its `testSizes.darwinVmTests` entry and a `testSizes.checks` entry for its `darwin-vm-test-evaluates-<name>` check.

What a passing run does not cover: how a person's Mac differs from the clone (hardware, FileVault, when the store volume mounts, the person's own state), Tart's or Virtualization.framework's correctness, and anything a desktop session would show.

## Remote builders

Remote builders are one Clan service, `nix-builders` (`clan/services/nix-builders/`, instance in `clan/inventory/services/nix-builders.nix`).
A change takes effect only after both the dispatcher and the builder are activated.

### Builders

A `builder` machine runs `nix-grpc-daemon` from nix-grpc-store on TCP 50051 in front of its nix-daemon, reachable over ZeroTier only.
NixOS opens the port on the `zt+` interfaces; Darwin, which has no per-interface firewall, binds the daemon to its ZeroTier address.

A NixOS builder runs `nix-sandbox-reaper` (`nixos/nix-sandbox-reaper.nix`), which removes the build directories a reset or a killed worker leaves behind, at boot and every 10 minutes.

launchd orders no job after another.
A Darwin builder's job therefore runs `/bin/wait4path` on the store, then polls once a second, for at most 60 seconds.
It polls for each daemon argument that is one of the machine's sops secrets or templates (its TLS key).

Only then does it exec the daemon, rather than failing once at boot before sops-install-secrets has written the key.
`/bin/wait4path` re-checks only when the mount table changes, so it is right for the store volume and can wait forever for a file.
A key that never appears costs the 60 seconds, after which the daemon fails and is relaunched as before (`flake.lib.launchdSecretPoll`).

The daemon requires a client certificate signed by the instance CA and grants the `trusted` role to each dispatcher's certificate CN.
`trustClients` makes its proxy user a Nix trusted user, so builds can import the unsigned paths a dispatcher sends.
The CA is the shared `nix-grpc-ca` clan var, whose private key is never deployed.
Every machine of the service has a `nix-grpc-cert` var signed by it, named by machine name and, on builders, by ZeroTier address.

### Dispatchers, and which work goes where

A `dispatcher` machine loads the `grpc://` store plugin and gets a `nix.buildMachines` entry, `grpc://[<zerotier address>]:50051` with the CA and its own certificate, for every builder it does not exclude.
Its plugin set also carries a build for the nix that `clan` wraps, from clan-core's own nixpkgs.
The plugin loads only into the libnixstore version it was built for, and `clan` runs from a different nixpkgs than the system.

- Stibnite dispatches x86_64-linux work to Magnetite and Pyrite, and Pyrite's entry is the only one advertising `kvm` for x86_64-linux.
- Magnetite dispatches aarch64-darwin work, nixbot's required darwin checks included, to Stibnite only, and excludes Pyrite.
- Rosegold and Argentum stay excluded from Magnetite until the binary cache holds nixbot's darwin outputs; deleting a name from Magnetite's `exclude` and redeploying Magnetite re-admits that machine, whose builder side is already in place.

### Laptops as builders, and an unreachable builder

The Darwin builders are laptops and serve builds opportunistically, on battery or AC; their nix-daemon runs at `Background` QoS with low-priority I/O so a dispatched build yields to the owner's work.
Unreachability is therefore ordinary, and nix 2.35 handles it in two ways:
- A build the caller or another builder can perform continues.
  The build hook logs `cannot build on '<store uri>'`, marks that machine disabled for the rest of its lifetime, and reconsiders the remaining machines or falls back to a local build.
- A build no remaining machine can perform fails outright, as an x86_64-linux build requiring `kvm` does while Pyrite is offline.
  It reports `missing system features` with `Required features: {kvm}` and never degrades into an unaccelerated or emulated build.

That second case is intended: vmTests are opt-in and outside PR gating, so an offline laptop costs a manual re-run rather than a red pull request.
Every builder URI sets `connect-timeout=5`, so a sleeping or off-network laptop is declared unreachable in seconds instead of after the plugin's default 30.
Once a builder has answered, the plugin rides out a dropped connection for its default `restart-grace` of 120 seconds before failing the build.

### The Linux builder on stibnite

`darwin/linux-builder.nix` gives stibnite an aarch64-linux builder: nixpkgs' `linux-builder-vz`, a NixOS VM on Apple's Virtualization framework.
It builds what the NixOS tests that run on the Mac itself need, `vmTests.aarch64-darwin.*`, whose guests are aarch64-linux; the tests run under QEMU on macOS, not in the builder.

- When it runs: on demand, neither at boot nor kept alive.
  Only a small listener runs from boot, a launchd daemon on `127.0.0.1:31022`; the VM boots when a build on stibnite needs aarch64-linux and powers off 5 minutes after the last one.
- Who can start it: any build on stibnite that needs aarch64-linux, by any account there, so every agent session too.
- What cannot start it: no schedule, check or dispatcher does, nor starts a test.
  Magnetite and Pyrite know stibnite for `aarch64-darwin` alone and without `nixos-test`, which every such test requires; `nix-builders-wiring` pins both, and `aarch64-linux` stays out of the registry and of `flake.lib.gatedSystems`.
  Both servers are trusted to use stibnite's nix-daemon.
- Start a test: `nix build -L .#vmTests.aarch64-darwin.<name>` on stibnite.
- Cost: up to 8 GiB of memory and 6 cores while the VM is on, none after.
  Its disk, `/var/lib/linux-builder/nixos.qcow2`, grows to at most 40 GiB and stays when the VM is off; do not count on macOS getting back what the guest deletes.
  Beside it lies the guest's system, about 1 GiB.
  To get the disk back, turn the builder off as below, delete that file and turn it on again, which makes an empty one.
  The builder's 4 jobs come on top of the 16 that CI may run on stibnite, and share its processors with them while the VM is on.
  Time Machine does not exclude the directory, so a backup copies the disk.
  To exclude it, after the first start: `sudo tmutil addexclusion /private/var/lib/linux-builder`.
- What runs as root: the listener and the VM's monitor `vzvm`, as nix-darwin's module has it.
- Who can reach it: no other machine; the port is on loopback, and the guest's own network is a NAT inside stibnite, shared only with other VMs there.
  Logging in needs `/etc/nix/builder_ed25519`, made on stibnite at the first start and readable by root alone.
  The guest's own host key is public in nixpkgs, so it proves nothing about who answers on the port.
- What it leaves alone: the store cleanup at 03:15 (`harmonia-gc`) deletes nothing the builder needs and does not wake it; the guest's store is its own.
- Logs: `/var/log/linux-builder.log` for the daemon, `/usr/bin/log show --last 10m --predicate 'subsystem == "systems.applicative.vzvm"'` for the VM.
- Turn it off until the next boot: `sudo launchctl bootout system/org.nixos.linux-builder`.
  On again: `sudo launchctl bootstrap system /Library/LaunchDaemons/org.nixos.linux-builder.plist`.
- Turn it off permanently: remove `linux-builder` from the imports in `machines/darwin/stibnite/default.nix` and activate, which also deletes `/var/lib/linux-builder`.
  `/etc/nix/builder_ed25519`, its `.pub` and the log stay and can be deleted by hand.

The guest is nixpkgs' published one, unchanged, because no machine of the fleet, nixbot included, can build an aarch64-linux system, and nixbot builds stibnite's configuration.
It comes from the `nixpkgs-linux-builder` input, one release of `nixpkgs-unstable`, a channel published only once this builder is built, so `cache.nixos.org` has the guest; the fleet's own nixpkgs channel does not wait for it.
The input is pinned to that release, because every move makes stibnite's next activation fetch about 1 GiB, and it gets no updates, security fixes included, until someone moves it:

```sh
curl -sIL https://channels.nixos.org/nixpkgs-unstable | grep -i '^location'  # the current release
# put its URL, followed by /nixexprs.tar.xz, into flake.nix, then:
nix flake lock
nix path-info --store https://cache.nixos.org "$(nix eval --raw .#darwinConfigurations.stibnite.config.nix.linux-builder.package.nixosConfig.system.build.toplevel)"
```

The last command prints the guest's path when it is published and `is not valid` when it is not.
Move the pin when a weekly nixpkgs update brings a security fix in Nix, the kernel or OpenSSH, and otherwise once a quarter.
That is enough only while the builder builds nothing but what stibnite itself evaluates from sources we trust.
Before the builder is offered to CI, to another person or for a foreign flake, the input has to return to the moving channel and its weekly updates.
An unpublished guest shows on the pull request as a red `nixbot/nix-build`, whose failure in `darwin-stibnite` names an aarch64-linux derivation; take another release then.

Settings on the host's side (cores, memory, disk size, port, idle timeout, `vz.package`, `additionalPaths`) leave the guest as it is; its services, networking and `nix.settings` do not.

macOS gives such a guest the Mac's bridge address as its DNS server, where `mDNSResponder` should answer from the wildcard address on port 53, and that bind fails while dnscrypt-proxy holds `127.0.0.1:53`.
The guest therefore runs its own dnscrypt-proxy with stibnite's DNS servers, handed over at each boot as systemd credentials on the kernel command line (`systemd-debug-generator(8)`).
After the first boot, `sudo ssh -o StrictHostKeyChecking=accept-new linux-builder 'cat /etc/resolv.conf; getent hosts cache.nixos.org'` shows whether that DNS works: `nameserver 127.0.0.1` and an address.
When it does not, the login still works, but a build that downloads something fails because it cannot resolve a name.

`checks.<system>.nix-builders-wiring` pins:
- the entries, store URIs, daemon TLS and access rules;
- the port opened only on the mesh interfaces;
- the absence of the retired ssh build accounts across machines, which no single machine's evaluation can see;
- that each Darwin builder's job waits for the store and polls, bounded, for every daemon argument under `/run` before the exec.

## Reference repositories

These are the upstream sources worth reading, by topic.
A local copy of one lies at `$(ghq root)/<host>/<owner>/<repo>`.
That root is `~/ghq`, except on magnetite, pyrite and stibnite, where the accounts of the host share one read-only tree, `/var/lib/ghq`.

- **Is there a copy?** `ghq list -p <name>` decides, because it reads the file system.
- **Get a missing one** with `ghq-sync <url>`, a program of this repository (`pkgs/by-name/ghq-sync/`). It makes a small clone, without history and old file contents, and tells your zoxide about it.
- **Read another revision** than the one checked out only after `ghq-sync --hydrate <rev> <path-or-owner/repo>`, which fetches the files that it needs.

The skill `dependency-source-acquisition` has the rest.

For clan orchestration, secrets, and networking:

- `clan/clan-core`: clan source
- `clan/clan-infra`: the primary production reference, flake-parts without import-tree
- `Qubasa/infra`, `Mic92/dotfiles`, `pinpox/nixos`: clan-core maintainers' own clan configurations
- `jfly/snow`, `Enzime/dotfiles-nix`, `onixcomputer/onix-core`: third-party clan usage

For the flake's module structure:

- `hercules-ci/flake-parts`: flake-parts source
- `vic/import-tree`: the auto-discovery mechanism
- `mightyiam/dendritic`: the original pattern description
- `vic/dendrix`, `drupol/infra`, `mightyiam/infra`, `GaetanLepage/nix-config`: reference implementations
- `molybdenumsoftware/nixpkgs.molybdenum.software`: a minimal dendritic plus clan combination
- `denful/den` and `sini/gen`: vocabulary and principles for aspects, entities, relations and policies; not adopted
- `https://gist.github.com/sini/23a94fc1265cc973ded1201c7326e7a9`: sini's analysis of how gen could restructure clan-core's inventory resolution and evaluation; upstream proposals, not adopted here
- `nix-community/nix-unit` and `cameronraysmith/nix-unit-flake-parts`: Nix unit testing

For the build, Kubernetes, and cloud-provisioning layers:

- `nix-community/buildbot-nix` and `Mic92/niks3`: the CI and binary-cache NixOS modules
- `arnarg/nixidy` and `arnarg/cluster`: ArgoCD rendered-manifest generation, with an example cluster configuration
- `Lillecarl/easykubenix` and `Lillecarl/hetzkube`: Cluster API on Hetzner, with an example
- `terranix/terranix`: the Terraform-from-Nix layer
- `syself/cluster-api-provider-hetzner`: the Cluster API infrastructure provider
- `hetznercloud/terraform-provider-hcloud`, `cloudflare/terraform-provider-cloudflare`, `carlpett/terraform-provider-sops`: Terraform providers in use
- `isindir/sops-secrets-operator`, `smallstep/helm-charts`: in-cluster secrets and PKI

### Domain modeling sources

The `preferences-domain-driven-architecture`, `preferences-event-driven-systems`, and `preferences-functional-programming-theory` skill packages synthesize three sources, and the skills' vocabulary is easier to follow with the attribution in hand:

- Scott Wlaschin, *Domain Modeling Made Functional* (2018). Practical type-driven patterns in F#: smart constructors, workflows as pipelines, making illegal states unrepresentable, railway-oriented programming
- Debasish Ghosh, *Functional and Reactive Domain Modeling* (2016). Algebraic foundations in Scala: signatures, algebras and interpreters, laws as specifications, the module algebra pattern
- Kevin Hoffman, *Real World Event Sourcing* (2024). Event sourcing depth in Rust: aggregate design, projections, process managers, operational concerns
