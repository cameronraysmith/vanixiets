---
linear_story_id: CAM-149
linear_story_identifier: CAM-149
linear_story_title: "Key every named module and derive clan role membership from the registry"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-149/key-every-named-module-and-derive-clan-role-membership-from-the
linear_story_state: Done
linear_team: CAM
linear_project: den-ready-fleet
last_synced_state: Done
last_synced_at: "2026-11-29T00:59:42Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-28T23:15:38Z", transition: "Backlog->Todo", outcome: "posted", note: "Issue CAM-149 created in Todo in project 06049a4f18a4 (Den-ready fleet architecture), team CAM, no label, with description seeded from proposal.md's Why and What Changes; state and project confirmed by read-only view; bind comment f92f0a9a posted; workspace confirmed by linear auth whoami" }
  - { at: "2026-11-28T23:55:15Z", transition: "Todo->In Review", outcome: "posted", note: "catch-up on verify.md creation: Linear read Todo while the local phase was In Review (first tasks.md checkbox and verify.md exist), so one transition straight to In Review fired with no comment for the skipped Todo->In Progress crossing; state confirmed In Review by read-only view; comment 607dbee3 posted; workspace confirmed by linear auth whoami" }
  - { at: "2026-11-29T00:59:30Z", transition: "archive->mirror", outcome: "posted", note: "project den-ready-fleet (06049a4f18a4): OpenSpec: fleet-host-registry-interface (324b364f), host-composition-interface (8540babc) and host-user-attachment-interface (87d31015) updated by stored id; no stored id or title match for bare-metal-install-path or graph-store-interface, so both were created parented to the project (c77552b0, 06fd17f0) and their ids stored in openspec/linear.yaml" }
  - { at: "2026-11-29T00:59:30Z", transition: "archive->mirror", outcome: "dropped", note: "world-assumptions exceeds Linear's document size limit (listed in defaults.archive_documents.unmirrored); spec mirror skipped" }
  - { at: "2026-11-29T00:59:42Z", transition: "In Review->Done", outcome: "posted", note: "after openspec archive succeeded and the mirror ran; state read back as Done; closing comment d03662b3 posted; workspace confirmed by linear auth whoami" }
---

## Why

A named module reached by two import paths is applied twice unless its author remembered to key it, and one fleet module already is (its list values are doubled on one server). Several clan role lists name hosts by hand even though the host registry already states the fact that decides membership, and one fact is written three times. The restated clan membership rule that every reader relies on is tested only against a literal fixture, so a clan update could make it drift without notice. A review of den, gen and clan for this fleet kept the current split and left exactly this work inside it: give every named module one identity, derive the memberships that follow from registry facts, move the one that is per-home data into the attachment, delete a disabled service, and hold the restated rule to clan's own resolution.

## What Changes

**Named module identity**
- From: a `flake.modules.<class>.<name>` value has no identity of its own; `exportAs` or a hand-written key dedups it where one was written.
- To: every named module carries the key `vanixiets/<class>/<name>`, so a configuration that reaches it on several paths applies it once. `exportAs` still gives one key to a module exported under several names.
- Reason: identity stated once, not remembered per module. Impact: non-breaking; host and home derivations are expected to stay identical.

**Membership rule held to clan**
- From: the repository's restatement of clan's role-membership rule is tested against a literal fixture only.
- To: a check compares it with clan's own resolution for every inventory instance and role, and fails on a mutated fixture.
- Reason: a clan update that changes the rule fails a check instead of drifting. Impact: one new check.

**Role membership derived from registry facts**
- From: wifi, the iroh recovery path and the overlay controller list their hosts by hand.
- To: wifi goes to every enrolled NixOS laptop, the iroh recovery listener to every enrolled NixOS host with no cloud provider, the overlay controller to the host carrying the `controller` tag; today these are the same hosts. Single-host roles (hermes, the graph store server, the omnigent server, the telemetry ingress, the build dispatchers) keep naming their host.
- Reason: a host added with those facts joins without a second edit. Impact: non-breaking today.

**Graph store token clients**
- From: the hosts that receive a person's graph store token are a hand list on the service instance, cross-checked against the person's attachments.
- To: the receiving homes are marked on their host-user attachments, the client role is computed from those marks, and the cross-check becomes "every marked attachment belongs to the person of a graph store access instance".
- Reason: the old cross-check would hold by construction once clients are computed; the new one still catches a mark no instance consumes. Impact: non-breaking; the same five hosts.

**Removals and single sources**
- The disabled openclaw service is deleted with its overlay, its encrypted vars and its topology entry.
- The omnigent server's public domain is defined once for the server role, the topology facts and the omnigent obligations.
- The per-host uid table of the omnigent worker accounts moves into the worker relation.
- dnscrypt-proxy's `enable` flag, which every importer sets, is deleted; importing the module is the decision. Home-manager `programs.<name>` modules (mergify, atomic, omp, omnigent) keep their flag as each home's off switch; fleet-services-trust's flag (set on two of four importers) and k3s-server's (no importer) are kept.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `host-composition-interface` (interface): every named module carries a key from its declaration, `exportAs` keeps multi-name identity; dnscrypt-proxy's `enable` is deleted, with the home-manager `programs.<name>` flags (mergify among them), `services.omnigraph.enable`, fleet-services-trust's and k3s-server's kept for stated reasons. Trust boundary: evaluation shows a module applied once per configuration and the drvPath comparison shows the derivations unchanged; neither shows that a module was correct to apply.
- `fleet-host-registry-interface` (interface): adds that the membership resolver agrees with clan's own resolution, judged by a check, and that the memberships following from registry facts are computed while single-host roles stay named. Trust boundary: the check compares two evaluations of the same declared inventory at the locked clan revision; it says nothing about a host's deployed services.
- `host-user-attachment-interface` (interface): the attachment gains a graph store client mark; the worker relation's per-host record gains the NixOS worker account's uid, from which the accounts are generated. Trust boundary: a recorded uid is not compared with the uid on disk.
- `graph-store-interface` (interface): an instance's clients are computed from the marked attachments of its person, and the inventory assertion fails on a mark no instance consumes. Trust boundary: the assertion reads declared data only; whether a home actually holds the token is the per-host obligation's and the deploy's.
- `bare-metal-install-path` (behavioral): the wireless association requirement targets every enrolled NixOS laptop of the registry instead of naming pyrite.
- `world-assumptions` (world): the assumption that clan's inventory resolves role membership by names and tags gains the equivalence check as its monitoring condition and cites clan's resolving function.

## Impact

- A new first-party declaration of `flake.modules` in `modules/flake-modules.nix` (replacing flake-parts' `flakeModules.modules`, so `modules/flake-parts.nix` is deleted); `modules/README.md`, `modules/lib/{export-as,composition}.nix` and `modules/nixos/r2-usage.nix` comments.
- A new check under `modules/checks/`.
- `modules/clan/inventory/services/{wifi,p2p-ssh-iroh,zerotier,omnigent,omnigraph-access}.nix`, `modules/clan/inventory/services/users/omnigent-workers.nix`; deleted `modules/clan/inventory/services/openclaw.nix`, `modules/clan/services/openclaw/`, `modules/nixpkgs/overlays/openclaw.nix`, four `vars/per-machine/cinnabar/` generators.
- `modules/lib/{host-users,fleet-workers,fleet-topology,omnigraph-access,omnigent-fleet-obligations,topology-facts}.nix`, `modules/checks/omnigraph-access-obligations.nix`, `modules/checks/inventory-members-agree.nix`.
- `modules/system/dnscrypt-proxy.nix` and the five host modules that set its flag.
- `packages/docs/diagrams/topology/` regenerated.
- Ordering: the graph store client requirement this change modifies is added by the in-progress change that introduced token delivery; this change archives after it.
