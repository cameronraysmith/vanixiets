## Context

The den/gen/clan review (`logs/den-clan-review-20261128/DETERMINATION.md`) kept the fleet's division of responsibilities: the typed registry `flake.fleet.hosts` and its relations own hosts, accounts and the host-user and worker relations; clan-core instantiates, holds vars and deploys; hosts compose named `flake.modules.<class>.<name>` modules; fleet obligations judge one host's own configuration. It found the work left inside that split narrow:

- Identity dedup by key is the one module-system gain den offers that is not general here (`logs/den-clan-review-20261128/R2.md` §3). flake-parts' `flake.modules` declaration (`extras/modules.nix` at flake-parts `ea2630b7`) wraps each value as `{ ... }: { _class; _file = "<flake>#modules.<class>.<name>"; imports = [ module ]; }` with no `key` (its own comment: `# TODO: set key?`). The repository keys a module only through `flake.lib.exportAs` (`modules/lib/export-as.nix`, about 10 call sites) or a hand-written `key` (about 28 sites).
- Of the 11 hand-written clan role sites, 6 can only be written by naming the host; 3 memberships follow from registry facts, 1 is per-home data, 1 service is disabled and kept only for removal, and one value is written three times (`logs/den-clan-review-20261128/R1.md`; site table in `logs/den-clan-review-20261128/U6.md`).
- Deriving omnigraph-access clients from the attachment relation empties the `strangers` clause of `flake.lib.omnigraphAccess.problems` (`logs/den-clan-review-20261128/R5.md` §1); derived members of services with vars need the `enrolled` guard (`R5.md` §4).
- `flake.lib.inventoryMembersIn` restates clan's rule and has only a literal-fixture test, so a clan update could make it drift (`logs/den-clan-review-20261128/O1.md`, M). Forcing clan's inventory and service resolution for the whole fleet costs about 0.16 s (`logs/den-clan-review-20261128/F2.md`, M3a and M3c).

Measured for this design (stock Nix, working tree):

- On magnetite's module `graph`, three named modules are reached on more than one path: `secrets` (12, keyed by `exportAs`), `node-exporter-textfile` (3, hand-keyed `vanixiets/node-exporter-textfile`) and `ntfy-alerter` (2: the clan service and magnetite's host module), which is unkeyed and applied twice: `vanixiets.secrets.ntfy-alerter.runtimeInputs` and `clan.core.vars.generators.ntfy-alerter.runtimeInputs` are both `[ ntfy-sh-2.37.2 ntfy-sh-2.37.2 ]`. The closure of magnetite's toplevel drv contains the deployed secret path `shared-ntfy-alerter_token` and no generator script.
- Over the registry: NixOS hosts tagged `laptop` = `[ pyrite ]`; NixOS hosts with `cloud == null` = `[ pyrite ]`; hosts tagged `controller` = `[ cinnabar ]`; enrolled = every host but blackphos and the phones.
- clan-core `78d5de23` resolves roles in `modules/clan/distributed-services.nix:46` through `clanLib.inventory.resolveTags` (`lib/inventory/default.nix:15`) and exposes the result at `flake.clan._services.allServices.<input>-<module>.instances.<instance>.roles.<role>.machines`, documented as an internal API. clan-core imports `flake-parts.flakeModules.modules` only in its own `flake.nix:77`.

Constraints: every step is one delivery commit, expected to leave every host and home derivation identical. Another in-progress change (token delivery for the graph store) introduced the omnigraph-access service and the requirement this change modifies; that change archives first.

## Goals / Non-Goals

**Goals:**

- Every named module carries one key derived from its class and name, set in one place.
- A check holds `flake.lib.inventoryMembersIn` to clan's own resolution for every instance and role.
- wifi, the p2p-ssh-iroh server and the zerotier controller are computed from registry facts; openclaw is gone; the omnigent domain is defined once for the server role, the topology facts and the omnigent obligations.
- The worker accounts' uids live in the worker relation, and the accounts are generated from it.
- omnigraph-access clients are computed from an attachment mark, and the inventory assertion keeps a clause with independent evidence.
- First-party system modules whose every importer sets their `enable` flag lose it; home-manager `programs.<name>` modules keep theirs.

**Non-Goals:**

- Moving nix-builders' builder list into a per-host builder record (`R1.md` site 7) or deriving the dispatcher policy.
- Deriving single-host roles (hermes, omnigraph server, omnigent server, otel ingress); they stay named.
- Removing hand-written inner `key`s made redundant by the automatic key.
- Moving stibnite's darwin worker account (uid and gid 551, `knownUsers`) out of its host module.
- Changing k3s-server; the open k3s-nixos-vm-tests change owns its next shape.
- Deregistering the `clawd` account on cinnabar's homeserver (runtime state).

## Decisions

### D1: Key every named module in the `flake.modules` declaration

- **Choice**: replace `inputs.flake-parts.flakeModules.modules` in `modules/flake-parts.nix` with a first-party flake-parts module, `modules/flake-modules.nix` (beside `modules/flake-parts.nix`, which wires the other flake-parts plumbing), that declares `options.flake.modules` with upstream's type, description and `apply`, except that the wrapper also sets `key = "vanixiets/${class}/${moduleName}"`. The `_file` label stays byte-identical (`"${toString moduleLocation}#modules.<class>.<name>"`), so `flake.lib.compositionRoutes` (`modules/lib/composition.nix`, `isWrapper`, `namedModule`) classifies exactly as before. The `generic` class stays unwrapped and unkeyed, as upstream leaves it. The file header names the upstream file and revision it restates and the upstream TODO it answers.
- **Rationale**: the declaration is the only place that sees both the class and the name of every value. A second declaration cannot add an `apply` (the module system rejects two), and a merging element type cannot see the name. Setting `key` on the existing wrapper adds no import level, so no list option is reordered.
- **Boundary**: vendored-versus-first-party. Twenty lines of flake-parts' declaration become first-party, so a flake-parts bump no longer changes them; if upstream adds a key, the first-party copy is deleted and the import restored.
- **Collapse**: two imports of the same `(class, name)` value become one application. That is the invariant; applying one value twice either fails (option declared twice) or duplicates list values, as `ntfy-alerter` shows on magnetite.
- **Alternatives considered**: a key at each definition site (the status quo, which missed `ntfy-alerter`); wrapping at each consumer (every host and home import list would change).

### D2: `exportAs` stays; hand-written keys stay

- **Choice**: `flake.lib.exportAs` keeps setting `vanixiets/<key>` on a value exported under several names. The automatic key is per name, so `terminal` and `jq` holding one value would otherwise still apply it twice.
- **Rationale**: two different identities: "this named slot" (automatic) and "this value under every name it is exported as" (`exportAs`). Key strings cannot collide: automatic keys carry a class segment, `exportAs` and hand-written keys do not.
- **Alternatives considered**: subsuming `exportAs` by having aggregates import parts by reference. That adds an import level and reorders list options; the compose-hosts change measured it changing the claude-sandbox and ubuntu homes.

### D3: One equivalence check between the resolver and clan

- **Choice**: `checks.x86_64-linux.inventory-members-agree`, a `flake.lib.mkJudgeCheck` over a comparator defined in the check file: for every instance of `flake.clan.inventory.instances` and every role it declares, the sorted names of `flake.clan._services.allServices.<input>-<module>.instances.<instance>.roles.<role>.machines` must equal `flake.lib.inventoryMembers instance role`; an instance absent from the resolved services is also a mismatch. Cases: `fleet` (the declared inventory against clan's resolution, 0 mismatches); `resolvedDropsMember` (clan's result for one role with one member removed, 1); `declaredGainsTag` (one declared role given an extra tag that a non-member carries, compared with clan's unchanged result, 1). `testSizes.checks.inventory-members-agree = { class = "medium"; measured = false; }`. One system, x86_64-linux.
- **Rationale**: the comparison is cheap (about 0.16 s to force the whole fleet's resolution, `F2.md`) and turns silent drift of the restated rule into a failing check. The two mutants show the comparator detects a difference from either side.
- **Boundary**: vendored-versus-first-party. The check reads clan-core's internal `_services` structure; a clan bump that moves it fails the check at evaluation, which is the drift alarm working, not a false pass. `modules/lib/inventory-members.nix` is not edited (its tests import it by store path, so an edit would change two more checks); the check's header documents the relation.
- **Alternatives considered**: reading `clanInternals.inventoryClass` (it carries per-machine module lists, not role membership); replacing `inventoryMembersIn` with clan's result (readers would force clan's evaluation, which the resolver exists to avoid).

### D4: Derived memberships, with the enrolment guard

- **Choice**:
  - wifi: `roles.default.machines = lib.genAttrs <hosts with class "nixos", tag "laptop", enrolled> (_: { settings.networks.fleet = { }; })`.
  - p2p-ssh-iroh: `roles.server.machines = lib.genAttrs <hosts with class "nixos", cloud == null, enrolled> (_: { })`.
  - zerotier: `roles.controller.tags.controller = { }`, with `allowedIps` moved from the machine's settings to `roles.controller.settings`. `modules/lib/fleet-topology.nix` now reads the controller's role-level settings as well as each machine's, so the move keeps the external members on the fleet map.
  - Predicates are written inline over `config.flake.fleet.hosts` in each instance file, as tincr's peer list is.
- **Rationale**: these three follow from facts the registry already states (`R1.md` sites 3, 4, 11). The `enrolled` guard keeps a derived member of a service with vars from failing at deploy (`R5.md` §4); the controller is selected by a tag carried by one enrolled host.
- **Alternatives considered**: a shared `flake.lib` predicate helper (three one-line filters do not earn one); new registry flags for single-host roles (the host name moved into the registry, `R1.md`).

### D5: Delete openclaw and everything only it uses

- **Choice**: delete `modules/clan/inventory/services/openclaw.nix`, `modules/clan/services/openclaw/` (module and README), `modules/nixpkgs/overlays/openclaw.nix` and its `"openclaw"` entry in `overlayOrder` (`modules/nixpkgs/compose.nix:23`), and `vars/per-machine/cinnabar/{clawdbot-claude-oauth,clawdbot-gateway-token,clawdbot-zai-coding-api,matrix-password-clawd}/`; rewrite the comments that name it as a peer (`modules/machines/nixos/cinnabar/matrix.nix:21`, `modules/nixpkgs/base-defaults.nix:26`, `modules/clan/inventory/services/hermes-agent.nix:36`, `modules/clan/services/hermes-agent/flake-module.nix:75,538`); regenerate `packages/docs/diagrams/topology/` with `just topology-generate`.
- **Rationale**: the instance is `enable = false` with zero footprint and kept only for this removal (`R1.md` site 2). Nothing else reads the overlay's `openclaw-gateway` or the four generators.
- **Boundary**: source-versus-delivered. cinnabar's toplevel is expected unchanged; the homeserver's `clawd` account is delivered state that stays until removed at runtime.
- **Cross-change note**: the open migrate-mesh-to-tincr change's fleet-mesh-interface scenario lists `clan/inventory/services/openclaw.nix` among the matches of a literal search; that change's owner drops the entry.

### D6: One definition of the omnigent domain

- **Choice**: `flake.lib.omnigentDomain = "omni.scientistexperience.net"`, defined in `modules/clan/inventory/services/omnigent.nix` beside the server role, read by that role's `settings.domain`, by `modules/lib/topology-facts.nix`'s `https "omnigent"` fact, and by `serverDomains.magnetite` in `modules/lib/omnigent-fleet-obligations.nix`, whose host key stays literal. The remaining copies at `modules/checks/perses-config.nix:168`, `modules/nixos/kanidm.nix:284-285`, `modules/terranix/cloudflare.nix:206` and `modules/clan/services/omnigent/README.md:82,94` stay literal: `terranix/cloudflare.nix` is a plain attribute set that `nixos/r2-usage.nix` imports raw, so it cannot take flake arguments; `kanidm.nix` is a NixOS module outside the omnigent service, so its OAuth origin stays literal; the fixture and README are text.
- **Rationale**: one fact, one place, as `flake.lib.matrixServerName` sits beside the homeserver.
- **Alternatives considered**: deriving `serverDomains` from the inventory's server role (it would read the role setting it judges); keeping the obligation's literal as independent evidence (rejected: the request is one copy; what the obligation still proves is that the clan service carries the declared value into `services.omnigent.domain` on the server).

### D7: Worker uids in the worker relation

- **Choice**: `flake.fleet.workers.<owner>.hosts.<host>` gains `uid : nullOr ints.positive` (default null), required when the host's class is `nixos` through the option's `apply`, which fails naming `flake.fleet.workers.<owner>.hosts.<host>.uid` when the uid is read, rather than a separate assert. `modules/clan/inventory/services/users/omnigent-workers.nix` generates `flake.clan.machines.<host>.users.users."omnigent-<owner>"` and its group for every (owner, NixOS host) pair of the relation, with the account settings it has today. The relation records magnetite (cameron 1003, janettesmith 1004) and pyrite (cameron 1002, janettesmith 1003).
- **Rationale**: the table's hosts repeat the relation (`U6.md`); the uids are allocations on disk and cannot be derived, so they move to the record that owns the pair.
- **Alternatives considered**: deriving uids by formula (would change existing accounts' uids on disk); moving stibnite's darwin account in the same step (it carries gid, `knownUsers` and darwin activation bookkeeping; a separate move).

### D8: An attachment mark for omnigraph-access clients, and an independent judge clause

- **Choice**: the attachment gains `omnigraphClient : bool` (default false), set true on argentum.cameron, magnetite.cameron, pyrite.cameron, rosegold.cameron and stibnite.crs58. The instance's client role is `lib.genAttrs <hosts with an attachment a where a.omnigraphClient and accountOf a == accountOf person> (_: { })`. `flake.lib.omnigraphAccess.problems` becomes `problemsIn { instances, hosts }` applied to the fleet, with clauses: the roles name one person; the server role has one machine; every attachment with `omnigraphClient = true` is an attachment of the person of some omnigraph-access instance (replacing `strangers`). `modules/checks/omnigraph-access-obligations.nix` gains `problemsIn` cases with their own judge: `consistent` (0), `markWithoutInstance` (1), `twoServers` (1), `twoPersons` (1). The per-host `failures` obligation and its cases are unchanged.
- **Rationale**: no existing field gives the client set (`R1.md` site 6); blackphos.crs58 stays unmarked on purpose. Once clients are computed from attachments of the person, `strangers` is empty by construction (`R5.md` §1). The new clause has evidence the derivation cannot produce: a mark is written on an attachment and the person on the instance, and a mark whose person has no instance is silently dropped by the derivation. The per-host obligation still fails a client whose home lacks `programs.omnigraph.enable` or reads another source.
- **Alternatives considered**: comparing the server policy's people with the marked attachments (per person, not per host; misses a mark on the wrong account); checking `programs.omnigraph.enable` in `problems` (reads evaluated homes, which `problems` avoids; `failures` already does it per host).

### D9: Delete `enable` where importing is the decision

- **Choice**: one rule separates the cases. A home-manager `programs.<name>` module keeps its `enable` option: that is home-manager's convention and each home's off switch, so mergify's, atomic's, omp's and omnigent's flags stay although every importer leaves them true. A first-party system module that every importer enables drops its flag: delete `services.localDnscryptProxy.enable` from `sharedOptions` in `modules/system/dnscrypt-proxy.nix`, unwrap its three `mkIf cfg.enable`, and delete `enable = true` from argentum, blackphos, rosegold, stibnite and pyrite. `services.omnigraph.enable` stays because its VM tests switch it through its options. Keep fleet-services-trust's flag (true on stibnite and blackphos only, of four importers) and k3s-server's (no importer). Apply the same rule to the other first-party `mkEnableOption`s under `modules/` and record each one's finding in tasks.md; a further deletion found there is added to the spec delta before its commit.
- Findings:

  | Flag | Declared in | Ours | Importers | Every importer sets true | Action |
  |---|---|---|---|---|---|
  | `programs.mergify.enable` | `modules/home/development/mergify.nix:18` | yes | every home importing `development` | yes (`mkDefault true` in the module; nothing sets false) | keep |
  | `services.localDnscryptProxy.enable` | `modules/system/dnscrypt-proxy.nix:128` | yes | 4 darwin (via `darwin-workstation`), pyrite | yes, all 5 | delete |
  | `services.fleet-services-trust.enable` | `modules/darwin/fleet-services-trust.nix:20` | yes | 4 darwin (via `darwin-workstation`) | no (stibnite, blackphos) | keep |
  | `k3s-server.enable` | `modules/nixos/k3s-server/default.nix:34` | yes | none | vacuous | keep |
  | `programs.atomic.enable` | `modules/home/ai/atomic/default.nix:54` | yes | the `ai` aggregate | yes (`mkDefault true`; nothing sets false) | keep |
  | `programs.omp.enable` | `modules/home/ai/omp/default.nix:126` | yes | `ai-omp`, worker homes | yes (`mkDefault true`; nothing sets false) | keep |
  | `programs.omnigent.enable` | `modules/home/ai/omnigent/default.nix:25` | yes | `ai-omnigent`, worker homes | yes (`mkDefault true`; nothing sets false) | keep |
  | `services.omnigraph.enable` | `modules/nixos/omnigraph.nix:470` | yes | magnetite, three VM tests | yes | keep |

- The five flags kept although every importer sets them true: `programs.mergify.enable`, `programs.atomic.enable`, `programs.omp.enable` and `programs.omnigent.enable` are home-manager `programs.<name>` modules, defaulting to true and serving as each home's off switch; `services.omnigraph.enable` belongs to an upstream-style service module that its VM tests switch through its options. fleet-services-trust and k3s-server stay as stated above. Every other flag's finding is in tasks.md 6.1.
- **Rationale**: two decisions for one fact let them disagree (compose-hosts design D6). None of these names an upstream option: nixpkgs, home-manager and nix-darwin declare no `services.localDnscryptProxy`.
- **Boundary**: source-only; no module sets `documentation.nixos.includeAllModules`, so deleting a first-party option changes no manual.

### D10: Verification

Every step is expected to leave every host and home derivation identical. Verification is:

1. Per step, a spot check `nix-stock eval --raw` of `<config>.system.build.toplevel.drvPath` for the hosts the step touches, before (at the step's parent commit) and after (at the step's commit), each read through `git+file://$PWD?rev=<commit>` so only committed trees are compared, recorded in the task:
   - module keys: all six NixOS and four darwin toplevels;
   - equivalence check: no host;
   - memberships, openclaw, domain: cinnabar, magnetite, pyrite and stibnite (stibnite for the overlay removal on darwin);
   - worker uids: magnetite and pyrite;
   - graph store clients: argentum, magnetite, pyrite, rosegold, stibnite, blackphos and cinnabar;
   - enable flags: all six NixOS and four darwin toplevels.
2. ONE derivation comparison over the whole stack: `nix run --accept-flake-config .#drv-diff -- --before <main> --after <stack tip> --allow openspec/changes/key-modules-and-derive-memberships/drv-delta.txt --systems "x86_64-linux aarch64-darwin" --vm-systems "x86_64-linux aarch64-linux" --workers 5`. Its allow-list (`drv-delta.txt`) names only checks expected to change: the new equivalence check (`added`); `fleet-alert` (it renders every `testSizes.checks` entry); `eval-fleet-topology` (its test embeds `modules/lib/fleet-topology.nix` by store path, which the controller-settings read changes); `fleet-topology-fresh` and every check that builds or consumes the docs package on each system (the topology files under `packages/docs/` are regenerated without openclaw); and `justfile-references` (its source is every file under `modules/`), unless the base allow-list `modules/apps/drv-diff-base-allow.txt` already names it at the parent. The omnigraph-access judge check keeps its drvPath: `mkJudgeCheck`'s derivation does not depend on its cases. No other attribute is declared. Six full comparisons are not run.

## Risks / Trade-offs

- [Risk] A module applied twice today produces output someone relies on; applying it once changes a host. → Mitigation: the module-keys spot check covers all ten toplevels. `ntfy-alerter` on magnetite is the one known case, and its doubled list reaches no toplevel input. A changed toplevel stops the step (Open Questions).
- [Risk] An imported flake module also imports flake-parts' `flakeModules.modules`, so `flake.modules` is declared twice. → Mitigation: evaluation fails at once with "already declared"; the task greps the imported flake modules before the edit.
- [Risk] clan-core's `_services` is an internal API and may move. → Mitigation: the check fails evaluation on a bump that moves it; the fix restates the accessor, the same work as restating the rule.
- [Risk] A derived predicate adds a host nobody intended (a new NixOS laptop gets wifi, a new non-cloud NixOS host gets the iroh listener). → Accepted: that is the purpose; the `enrolled` guard keeps an unenrolled host out.
- [Trade-off] The omnigent obligation no longer catches a typo between two copies of the domain. → Accepted: there is one copy; the obligation still proves the value reaches the server's configuration.
- [Trade-off] The first-party `flake.modules` declaration must be compared with upstream on each flake-parts bump. → Accepted: twenty lines, and the header names what to compare.
- [Risk] The graph-store-interface delta modifies a requirement that the in-progress token-delivery change adds. → Mitigation: this change archives after that one.

## Migration Plan

- Six delivery commits in order: module keys; equivalence check; memberships, openclaw and the domain; worker uids; graph store clients; enable flags. Each carries its spot check; the stack is accepted by the one `drv-diff`.
- No host's derivation is expected to change, so no deploy is required; each host picks the stack up at its next deploy with an identical system.
- Deleting the openclaw vars directories removes encrypted files nothing reads; the homeserver's `clawd` account remains until removed at runtime.
- Rollback: revert the commit; no state migrates.

## Open Questions

- If a module-keys spot check shows a host toplevel change (a module applied twice today whose doubled output reaches the system), does the stack accept it as a correction declared in `drv-delta.txt`, or remove the duplicate import first so the keying step stays identical? The step stops and returns the `nix-diff` trace for that decision.
