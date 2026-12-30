---
title: Darwin build access
description: How the fleet reaches its aarch64-darwin stores, and why the remote builder and the remote store are two mechanisms rather than one
sidebar:
  order: 9
---

Nix evaluation is portable and nix building is not.
Magnetite, which runs the fleet's CI build service, is x86_64-linux, so it can evaluate an aarch64-darwin derivation and cannot build one.
Remote building is declared once for the whole fleet by the `nix-builders` clan service (`modules/clan/services/nix-builders/`, instance in `modules/clan/inventory/services/nix-builders.nix`), which gives each machine a `builder` role, a `dispatcher` role, or both.
Stibnite is the primary aarch64-darwin builder, and rosegold and argentum are opportunistic ones: laptops that take darwin work when they are awake and on the mesh.
No dispatcher sends work to rosegold or argentum yet; their builder side is in place, and each dispatcher excludes them.
Before that service, only stibnite was declared as a darwin build target, and before that nothing was, which left darwin derivations without a build target at all rather than with a slow one.

## Two mechanisms, two callers

The two ways to reach another machine's store are not interchangeable, and treating one as a synonym for the other is the mistake this page exists to prevent.

A remote builder is `nix.buildMachines` on the caller, or `--builders` on one invocation.
The caller's nix daemon copies the input closure out to the builder, builds there, and copies the output closure back, so the result exists in the *caller's* store.
That is what a caller wants when the verdict is wanted locally: a CI service that will sign the output and push it to the binary cache, or an operator on magnetite who feeds the result to a later local step.

A remote store build is `--store ssh-ng://…`, or `--eval-store` for the mirror-image split.
Evaluation stays with the caller and the entire build happens inside the builder's store: the derivation and its source inputs are copied there, while the output closure is not copied back.
That is what a caller wants when its own store is empty and stays empty: an ephemeral CI runner, a fresh container, an installer image.
For such a caller, a remote builder would spend the job populating a store that is about to be discarded.
With a remote store build nothing lands locally, so a caller that needs the output path locally wants the builder instead.

| | Remote builder | Remote store |
|---|---|---|
| Configured as | `nix.buildMachines`, set by the service's `dispatcher` role | nothing in the service: `--store ssh-ng://<host>.vanixiets.internal` on one invocation, under the caller's own login |
| Evaluation | caller | caller |
| Build | the builder | the builder |
| Output closure | copied back to the caller | stays in the builder's store |
| Intended caller | nixbot building `checks.aarch64-darwin`, or a developer or operator who needs an aarch64-darwin result locally, such as building or testing Darwin configurations from magnetite | a machine whose store is empty and stays empty |

The service configures only the remote builder.
Each dispatcher's entry names the builder as `grpc://[<builder's mesh address>]:50051?ca-cert=/run/nix-grpc-store/ca.crt&connect-timeout=5`, the address being the builder's `address` in the host registry, and the `nix-builders-wiring` check pins that URI and every other field of the entry.
The client key that URI needs is mode `0400`, owned by root, or by `nix-grpc-daemon` on a machine that also builds, because the dispatcher's build hook runs as root inside its nix daemon.
A user's own `nix` therefore cannot open a `grpc://` store, and a remote store build goes over that user's ssh login instead.

## Who dispatches to whom

Stibnite dispatches to magnetite and pyrite, for native x86_64-linux work and x86_64-linux kvm work respectively, and does not dispatch to rosegold or argentum.
Magnetite dispatches aarch64-darwin work, nixbot's included, to stibnite only, with `builders-use-substitutes` so a builder fetches from the shared binary cache what it can rather than receiving it over the private network, and does not dispatch to pyrite.
Pyrite dispatches x86_64-linux work to magnetite and aarch64-darwin work to stibnite, also with `builders-use-substitutes`, and builds locally when neither is reachable.
Every dispatcher excludes rosegold and argentum until the binary cache holds nixbot's darwin outputs; re-admitting one means deleting its name from a dispatcher's `exclude` in `modules/clan/inventory/services/nix-builders.nix` and redeploying that dispatcher.
Every builder grants every other dispatcher's certificate the `trusted` role, so an exclusion decides only where a dispatcher sends work, not who may connect.

On every builder, darwin included, `nix-grpc-daemon` listens on port 50051 in front of the local nix daemon.
A NixOS builder binds the wildcard through socket activation and opens the port only on its mesh interfaces; nix-darwin has no per-interface firewall, so a darwin builder binds its mesh address instead and keeps the daemon running.
A darwin laptop accepts dispatched builds on battery or AC.
Darwin builders also run the nix daemon with `nix.daemonProcessType = "Background"` and `nix.daemonIOLowPriority = true`, so the owner's foreground work keeps the CPU and disk.
Those two settings are host-wide and apply to the owner's local builds too.

A builder that cannot be reached is skipped rather than waited on.
Every dispatcher's store URI sets `connect-timeout=5`, well below the plugin's 30 s default, so an asleep or off-mesh laptop does not hold a build for half a minute.
After its connection retries Nix marks that builder disabled for the rest of the build hook's lifetime and reconsiders the remaining builders, or builds locally where it can.
Work that only the missing builder could take fails as `missing system features` rather than degrading to some other route.

## What the builder entries claim, and why

`systems` is `aarch64-darwin` alone on every darwin builder.
`nix config show extra-platforms` on stibnite reports `aarch64-darwin` and nothing else, so advertising `x86_64-darwin` would route derivations the machine refuses to build.

Stibnite's `maxJobs` is 16.
Stibnite has 18 logical cores and 64 GiB of memory, and most darwin work dispatched to it is small derivations whose cost is the latency of each dispatch rather than CPU.
The cost of that share is that 16 jobs can oversubscribe memory when colima, which takes 48 GiB, runs during several large builds.

Rosegold's and argentum's `maxJobs` is 2.
Their machine files record no hardware notes to size a share from, so they take the service contract's fallback of 2 rather than a number chosen without measurement.

`speedFactor` is 1 on all three darwin builders.
Nix compares speed factors only among machines that can build the same system, and with equal factors the scheduler chooses among them by current load.

Stibnite's `supportedFeatures` is `apple-virt` and `big-parallel`, and rosegold's and argentum's is `big-parallel` alone.
Stibnite is the only machine whose `apple-virt` has been confirmed.
`benchmark` is dropped because timings taken on a laptop under interactive load are not measurements, and `nixos-test` is dropped because it is a Linux sandbox capability that nix lists unconditionally.

## One build identity per machine

Building on another machine needs no ssh login and no account on the builder.
Each builder runs `nix-grpc-daemon` in front of its nix daemon and requires mutual TLS against the instance CA, the shared `clan.core.vars` generator `nix-grpc-ca`, whose private key is never deployed.
Each machine holds one certificate from that CA, the generator `nix-grpc-cert`, with the machine's name as CN, presented as server by a builder and as client by a dispatcher.
A builder grants the `trusted` role only to a certificate whose CN names another dispatcher.

The daemon's proxy user is a Nix trusted user, because an untrusted user cannot receive unsigned store paths that a caller evaluated itself.
That membership is store-root-equivalent on the builder: a trusted dispatcher can cause arbitrary paths to enter the store and influence what the daemon trusts.

The `nix-builders-wiring` check pins each builder's CA, certificate and CN rules, and that the build accounts (`builder`, `nixbuild`) and the `nix-remote-build` keys of the retired ssh transport stay gone.
No login key authorizes building on another machine.

## What an operator must do

Adding a builder or a dispatcher is an entry under `roles.builder.machines` or `roles.dispatcher.machines` in `modules/clan/inventory/services/nix-builders.nix`; a builder's entry names its systems, features, job share and its `address`, read from the host registry.
The `nix-builders-wiring` check lists the builders and dispatchers and every entry each dispatcher schedules, so the same change updates its lists and expected entries.

Run `clan vars generate <machine>` for each machine the change adds or whose builder addresses change, and commit the result under `vars/`.
The CA, generator `nix-grpc-ca`, is generated once and shared by every machine; each machine's certificate, generator `nix-grpc-cert`, is signed by it at generation time and regenerated when its subject alternative names change, as they do when a machine becomes a builder.

Deploy every builder and every dispatcher the change touches: `clan machines update magnetite` or `clan machines update pyrite` for the NixOS ends, and `just activate` on stibnite, rosegold and argentum for the darwin ends.
A dispatcher's deploy installs its build-machine entries, the `grpc://` store plugin and the links to its certificate, key and CA under `/run/nix-grpc-store`, and a builder's installs `nix-grpc-daemon` with its certificate and the CN rules that name the dispatchers.

## What CI asks of the darwin builders

nixbot on magnetite builds `checks.aarch64-darwin` alongside `checks.x86_64-linux`, and requires both.
`nixbot.toml` sets `attribute = "checks"`, and `modules/nixos/nixbot.nix` sets both `buildSystems` and `evalSystems` to `[ "x86_64-linux" "aarch64-darwin" ]`.
`evalSystems` is what scopes the attribute, so aarch64-linux, which no builder here serves, is never evaluated.

Every darwin builder is a laptop without guaranteed availability, and the darwin checks gate CI all the same: a failed darwin attribute fails the build, and so does one no Mac could build.
With no Mac builder reachable nothing lands; in an emergency, `attribute = "checks.x86_64-linux"` in `nixbot.toml` restricts nixbot to the Linux checks from the first commit that carries it, with no deploy.
Until 2026-11-25 the darwin checks were best-effort, which let a real darwin regression go green; the analysis of telling an absent Mac from a failed check is in commit `7b4f12bb`.

The builds run on stibnite, the only Mac magnetite dispatches to, at Background QoS with low-priority I/O like all work on a darwin builder.
The `nixbot-wiring` check pins CI's system scope and that no darwin check carries hercules-ci's `ignoreFailure`.

## Related

- [Build service topology](/concepts/build-service-topology/): the CI service kept separate from these development builders
- [Clan Integration](/concepts/clan-integration/): how `clan machines update` deploys these ends
- [Secrets management](/guides/secrets-management/): how `clan.core.vars` credentials reach a service
