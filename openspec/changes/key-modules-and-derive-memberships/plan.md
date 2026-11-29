# Key every named module and derive clan role membership Implementation Plan

> **For agentic workers:** Use superpowers:subagent-driven-development
> to implement this plan task-by-task.

**Goal:** Give every `flake.modules.<class>.<name>` value one key, hold the restated clan membership rule to clan's own resolution, compute the role memberships that follow from registry facts, and remove duplicated or dead declarations, in six commits that each leave every host and home derivation identical.

**Architecture:** One first-party declaration of `flake.modules` sets the key (design D1, D2); one judge check compares `flake.lib.inventoryMembers` with clan-core's `_services` resolution (D3); inventory instances compute members from `flake.fleet.hosts` and its relations (D4, D7, D8); deletions remove openclaw and redundant `enable` flags (D5, D9); one definition replaces three copies of the omnigent domain (D6). Specs: `specs/{host-composition-interface,fleet-host-registry-interface,host-user-attachment-interface,graph-store-interface,bare-metal-install-path,world-assumptions}/spec.md`.

**Tech Stack:** Nix flake-parts with import-tree, clan-core `78d5de23`, NixOS, nix-darwin, home-manager; `nix-stock`, `flake.lib.mkJudgeCheck`, `drv-diff`.

**Spec:** `openspec/changes/key-modules-and-derive-memberships/design.md` and the six delta specs above; the task list is `tasks.md`.

**Grounding.** Read in the working tree while drafting: flake-parts `extras/modules.nix` at `ea2630b7`; clan-core `lib/inventory/default.nix:15` and `modules/clan/distributed-services.nix:46,98-150` at `78d5de23`; magnetite's `graph` and `vanixiets.secrets.ntfy-alerter.runtimeInputs` (doubled today); the registry predicates (wifi and iroh `["pyrite"]`, controller `["cinnabar"]`). This plan configures no vendored consumer (no collector, exporter or probe argument list changes), so no consumer argument list is recorded.

**Version control.** The working copy is a shared development join: the implementer runs no mutating `jj`/`git` command without the go-ahead of whoever integrates the chain, and each group's commit is routed as that person directs.

## Global Constraints

- Key spelling: `vanixiets/<class>/<name>`; the wrapper's `_file` stays `"${toString moduleLocation}#modules.<class>.<name>"`; `generic` stays unwrapped.
- New check name `inventory-members-agree`, x86_64-linux only, `testSizes.checks.inventory-members-agree = { class = "medium"; measured = false; }`.
- Attachment field `omnigraphClient : bool`, default false. Worker field `uid : nullOr ints.positive`, default null, required on NixOS hosts.
- Worker uids: cameron magnetite 1003, pyrite 1002; janettesmith magnetite 1004, pyrite 1003.
- `flake.lib.omnigentDomain = "omni.scientistexperience.net"`.
- Every step leaves every host and home drvPath identical; per-step spot checks per `tasks.md`; one `drv-diff` over the stack with `drv-delta.txt`.

## Review Focus

1. A module applied twice today whose doubled output reaches a toplevel: the group 1 spot check over all ten toplevels catches it (Task 1, Step 5).
2. clan's resolution includes an instance or role the declared inventory lacks, or the reverse: the comparator iterates declared instances and roles and also reports a declared instance with no resolved counterpart (Task 2, Step 1 case `fleet`).
3. A derived predicate selects an unenrolled host: the `enrolled` guard is in both predicates (Task 3, Steps 2-3).
4. The zerotier controller's `allowedIps` moving from machine to role settings changes cinnabar: settings JSON and cinnabar's drvPath compared (Task 3, Steps 1 and 8).
5. A mark on an attachment of a person with no instance: the `markWithoutInstance` case (Task 5, Step 1).

---

### Task 0: Re-read before editing

- [ ] **Step 1:** Re-read every file the group edits at the stack's current parent; line numbers in `tasks.md` are valid only at drafting time.
- [ ] **Step 2:** Confirm the token-delivery change's omnigraph-access files (`modules/lib/omnigraph-access.nix`, `modules/clan/inventory/services/omnigraph-access.nix`, `modules/checks/omnigraph-access-obligations.nix`) are on main before group 5.

### Task 1: Key every named module (tasks 1.1-1.7)

**Files:**
- Create: `modules/flake-modules.nix`
- Modify: `modules/flake-parts.nix`, `modules/README.md` ("The unit"), `modules/lib/export-as.nix` (header)

**Interfaces:**
- Produces: `config.flake.modules.<class>.<name>` values whose applied wrapper carries `key`.

- [ ] **Step 1: Record the baseline** — tasks 1.1 and 1.2.
- [ ] **Step 2: Observe the failing property** — `nix-stock eval --json .#nixosConfigurations.magnetite.config.vanixiets.secrets.ntfy-alerter.runtimeInputs --apply 'map (p: p.name)'`. Expected now: `["ntfy-sh-2.37.2","ntfy-sh-2.37.2"]`.
- [ ] **Step 3: Write the declaration.** Upstream's declaration with one added attribute in the wrapper:

```nix
addInfo =
  class: moduleName:
  if class == "generic" then
    module: module
  else
    module:
    { ... }:
    {
      key = "vanixiets/${class}/${moduleName}";
      _class = class;
      _file = "${toString moduleLocation}#modules.${escapeNixIdentifier class}.${escapeNixIdentifier moduleName}";
      imports = [ module ];
    };
```

  Type, description, example and `apply = mapAttrs (k: mapAttrs (addInfo k))` as upstream. Drop the upstream import from `modules/flake-parts.nix`.
- [ ] **Step 4: Verify** — Step 2's command gives `["ntfy-sh-2.37.2"]`; tasks 1.4 and 1.5.
- [ ] **Step 5: Spot check** — task 1.6; ten drvPaths equal.
- [ ] **Step 6: Commit** — task 1.7, `refactor(modules): key every named module by class and name`.

### Task 2: Equivalence check (tasks 2.1-2.4)

**Files:**
- Create: `modules/checks/inventory-members-agree.nix`

**Interfaces:**
- Consumes: `self.lib.inventoryMembersIn : machines -> instance -> role -> [string]`, `self.lib.mkJudgeCheck : pkgs -> { name, judge, cases } -> drv`, `self.clan.inventory.{machines,instances}`, `self.clan._services.allServices`.
- Produces: `mismatches : { machines, instances, resolved } -> [string]` (local), where `resolved.<instance>.<role>` is a sorted list of machine names read from `allServices.*.instances`.

- [ ] **Step 1: Write the cases first** — `fleet` (real `machines`, `instances`, `resolved`; 0), `resolvedDropsMember` (`resolved` with the first member of the first non-empty role removed; 1), `declaredGainsTag` (one declared role given `tags.<t> = { }` where `<t>` is a tag a non-member carries; 1).
- [ ] **Step 2: Implement `mismatches`** — for each declared instance and each name in `attrNames instance.roles`: compare `inventoryMembersIn machines instance role` with `resolved.${instance}.${role} or null`; emit `"<instance>.<role>: declared [..] resolved [..]"` on difference, and `"<instance>: no resolved instance"` when absent.
- [ ] **Step 3: Verify** — tasks 2.1 and 2.2.
- [ ] **Step 4: Commit** — `feat(checks): hold the membership resolver to clan's resolution`.

### Task 3: Memberships, openclaw, domain (tasks 3.1-3.9)

**Files:**
- Modify: `modules/clan/inventory/services/{wifi,p2p-ssh-iroh,zerotier,omnigent,hermes-agent}.nix`, `modules/clan/services/hermes-agent/flake-module.nix`, `modules/machines/nixos/cinnabar/matrix.nix`, `modules/nixpkgs/{compose,base-defaults}.nix`, `modules/lib/{topology-facts,omnigent-fleet-obligations}.nix`, `packages/docs/diagrams/topology/*`
- Delete: `modules/clan/inventory/services/openclaw.nix`, `modules/clan/services/openclaw/`, `modules/nixpkgs/overlays/openclaw.nix`, `vars/per-machine/cinnabar/{clawdbot-claude-oauth,clawdbot-gateway-token,clawdbot-zai-coding-api,matrix-password-clawd}/`

**Interfaces:**
- Produces: `flake.lib.omnigentDomain : string`.

- [ ] **Step 1: Baseline** — task 3.1.
- [ ] **Step 2: wifi** — `lib.genAttrs (lib.attrNames (lib.filterAttrs (_: h: h.class == "nixos" && h.enrolled && lib.elem "laptop" h.tags) config.flake.fleet.hosts)) (_: { settings.networks.fleet = { }; })`; task 3.2.
- [ ] **Step 3: iroh** — same filter with `h.cloud == null` in place of the tag; task 3.3.
- [ ] **Step 4: zerotier** — task 3.4.
- [ ] **Step 5: openclaw** — task 3.5, then 3.6.
- [ ] **Step 6: domain** — task 3.7.
- [ ] **Step 7: Spot check** — task 3.8.
- [ ] **Step 8: Commit** — `refactor(clan): derive registry-decided roles, delete openclaw, write the omnigent domain once`.

### Task 4: Worker uids (tasks 4.1-4.6)

**Files:**
- Modify: `modules/lib/fleet-workers.nix`, `modules/clan/inventory/services/users/omnigent-workers.nix`

**Interfaces:**
- Produces: `flake.fleet.workers.<owner>.hosts.<host>.uid : nullOr ints.positive`.

- [ ] **Step 1: Baseline** — task 4.1.
- [ ] **Step 2: Field and values** — task 4.2; the assert reads the host's class from `flakeConfig.flake.fleet.hosts.<host>.class`.
- [ ] **Step 3: Generate the accounts** — task 4.3; pairs from `lib.concatMapAttrs` over owners and their hosts filtered to class `nixos`.
- [ ] **Step 4: Mutant** — task 4.4.
- [ ] **Step 5: Spot check and commit** — tasks 4.5, 4.6, `refactor(users): generate worker accounts from the worker relation`.

### Task 5: Graph store client marks (tasks 5.1-5.7)

**Files:**
- Modify: `modules/lib/host-users.nix`, `modules/clan/inventory/services/omnigraph-access.nix`, `modules/lib/omnigraph-access.nix`, `modules/checks/omnigraph-access-obligations.nix`

**Interfaces:**
- Consumes: `flake.lib.accountOf : string -> string`, `flake.fleet.hosts.<host>.users.<account>.omnigraphClient`.
- Produces: `flake.lib.omnigraphAccess.problemsIn : { instances, hosts } -> [string]`; `problems = problemsIn { instances = <fleet instances>; hosts = config.flake.fleet.hosts; }`.

- [ ] **Step 1: Write the cases first** — in the check, with `judge = case: self.lib.omnigraphAccess.problemsIn case.input`: `consistent` (0), `markWithoutInstance` (a marked attachment of an account whose person has no instance; 1), `twoServers` (1), `twoPersons` (1).
- [ ] **Step 2: Field and marks** — task 5.2.
- [ ] **Step 3: Derived client role** — task 5.3.
- [ ] **Step 4: `problemsIn`** — task 5.4; the mark clause collects `(host, account)` pairs with `omnigraphClient` and keeps those whose `accountOf account` is no instance's `accountOf person`.
- [ ] **Step 5: Verify, spot check, commit** — tasks 5.5, 5.6, 5.7, `refactor(omnigraph-access): mark clients on their attachments`.

### Task 6: Enable flags (tasks 6.1-6.7)

**Files:**
- Modify: `modules/home/development/mergify.nix`, `modules/checks/omnigent-workers.nix`, `modules/system/dnscrypt-proxy.nix`, `modules/machines/darwin/{argentum,blackphos,rosegold,stibnite}/default.nix`, `modules/machines/nixos/pyrite/default.nix`

- [ ] **Step 1: Classify** — task 6.1.
- [ ] **Step 2: Baseline** — task 6.2.
- [ ] **Step 3: mergify** — task 6.3.
- [ ] **Step 4: dnscrypt-proxy** — tasks 6.4, 6.5.
- [ ] **Step 5: Spot check and commit** — tasks 6.6, 6.7, `refactor(modules): delete enable flags every importer sets`.

### Task 7: Stack acceptance (tasks 7.1-7.4)

- [ ] **Step 1:** Task 7.1 corrects `drv-delta.txt` at main.
- [ ] **Step 2:** Task 7.2, the one `drv-diff` (about 17 minutes); it is returned to whoever integrates the chain to run, with its expected duration, rather than started by an implementing agent.
- [ ] **Step 3:** Tasks 7.3 and 7.4.
