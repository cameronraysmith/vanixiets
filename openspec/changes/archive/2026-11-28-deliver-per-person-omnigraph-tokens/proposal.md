---
linear_story_id: CAM-146
linear_story_identifier: CAM-146
linear_story_title: "Give cameron his own omnigraph actor, delivered to his homes"
linear_story_url: https://linear.app/cameronraysmith/issue/CAM-146/give-cameron-his-own-omnigraph-actor-delivered-to-his-homes
linear_story_state: Done
linear_team: CAM
last_synced_state: Done
last_synced_at: "2026-11-28T23:39:56Z"
review_round: 0
max_review_rounds: 3
attempt_log:
  - { at: "2026-11-28T19:59:14Z", transition: "Backlog->Todo", outcome: "posted", note: "Created CAM-146 in Todo (team CAM, no project) on proposal.md; a new story was asked for; description seeded from proposal.md's Why and What Changes" }
  - { at: "2026-11-28T20:02:15Z", transition: "Todo->In Progress", outcome: "posted", note: "Groups 1 to 5 of tasks.md checked after the evaluations and the builds on magnetite" }
  - { at: "2026-11-28T23:39:56Z", transition: "In Progress->Done", outcome: "posted", note: "archived after the deployed-host tasks were done; the story had stayed In Progress through verify, so In Review was not posted; closing comment added; state read back as Done" }
  - { at: "2026-11-28T23:39:56Z", transition: "archive->mirror", outcome: "dropped", note: "no linear_project bound, and openspec/linear.yaml mirrors no graph-store-interface document; spec mirror skipped" }
---

## Why

The only bearer token a person can use against magnetite's omnigraph server is `admin`'s, and it reaches a host only when someone pipes it into that host's secure store by hand (`omnigraph credentials set --target magnetite --stdin`).
On 2026-11-28 only stibnite held it; pyrite, rosegold, magnetite and cinnabar held nothing, and magnetite and cinnabar have no secure store at all (`logs/omnigraph-clients-20261128-143055.md` §2).
So OmniGraph Studio on pyrite could not connect, every host needs a hand step that a lost `~/.omnigraph/auth-state` file or a rotation of `admin`'s token undoes, and each host that does hold a token holds the operator's full rights.

## What Changes

Decisions tagged `D<n>` are developed in `design.md`.

**A person's own actor on the server**
- From: the server knows `admin`, the seed actor, `monitor` and the cluster actor; no actor belongs to a person.
- To: the server knows `cameron`, a bearer-token actor whose token is the shared generator `crs58-omnigraph-token`, added through `services.omnigraph.extraBearerTokenFiles` beside `monitor` (D1, D2).
- Reason: a person's rights can be narrower than the operator's, and the person's token can be rotated or revoked without touching `admin`'s.
- Impact: non-breaking; `omnigraph-bearer-tokens` and so `admin`'s token are unchanged.

**What the person may do**
- From: the policies name `operators`, `cluster-operators`, `seeders` and `monitors`.
- To: a group `people` lists `cameron`; `server.policy.yaml` grants it `graph_list`, and `examples.policy.yaml` grants it `read`, `invoke_query`, `change`, `branch_create` and `branch_merge`, and nothing else: no `schema_apply` (which a graph's deletion by `cluster apply` also needs), `branch_delete`, `export`, `maintain`, `reclaim` or `config_manage` (D3).
- Reason: a person queries, loads and branches on the example graphs; changing a graph's schema or removing data stays with the operators.
- Impact: the grants reach the served root only through `cluster apply`, run by hand after magnetite's deploy.

**Where the token is delivered**
- From: no host holds a person's token declaratively.
- To: a clan service `omnigraph-access` whose `client` role lists stibnite, pyrite, argentum, rosegold and magnetite; each member declares the shared entry, owned by its own attachment of the person (crs58 on stibnite, cameron elsewhere); the `server` role on magnetite names the same entry as the actor's token (D4, D5).
- Reason: the role's machine list is the one record of where the token lives, and no host reads another host's configuration.
- Impact: blackphos, cinnabar, electrum, galena and scheelite, which also carry the person's home, get no token.

**What the person's home reads**
- From: the home's `magnetite` target reads its token from the OS secure store.
- To: where the host delivers the token to the home's account, the target names the delivered file (`auth.source.file`); elsewhere it keeps the secure store (D6).
- Reason: the CLI and Studio connect without a hand-stored credential, also on magnetite, which has no secure store.
- Impact: on stibnite the keychain item stored by hand becomes unused and is removed after the deploy; old `omnigraph studio` links there stop matching, because Studio's link binding includes the auth source.

**Drift**
- From: nothing ties the entry, its owner, the home's source and the server's actor together.
- To: a fleet obligation `omnigraphAccess` fails a machine check when a host declares the entry but no attachment of the person owns it, when the owning home has no `programs.omnigraph.enable` or its target reads another source, and on the server when the actor's file is not the entry's; the machine checks also assert that every client is a host of the person (D7).
- Reason: each of the four is a silent failure at run time: an unreadable file, a home asking an empty store, or a server rejecting a token the home holds.
- Impact: the registry of fleet obligations gains one key.

Not in this change: per-host actors (one token per host rather than per person); delivering the token to the person's other hosts, cloud hosts included; pinning Studio's agent command; any second person.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `graph-store-interface` (interface): adds that the `omnigraph-access` service declares the person's shared token on its members with the attachment's ownership, that the person's home on a client reads the delivered file, and that the `omnigraphAccess` obligation and the inventory assertion hold them together; modifies `The monitor actor reads and nothing else`, which lists the server's bearer-token actors and their grants, to add the person's actor and the `people` group. Trust boundary: the configuration names the file and the actor; whether the token on a host equals the one the server assembled depends on both being deployed from the same vars, and what the actor may do depends on `cluster apply` having reached the served root.

## Impact

- `modules/clan/services/omnigraph-access/flake-module.nix`, `modules/clan/inventory/services/omnigraph-access.nix` and `modules/lib/omnigraph-access.nix` (new).
- `modules/lib/inventory-members.nix` (`flake.lib.inventorySettingValues`, moved from `modules/lib/fleet-topology.nix`, which now reads it, and its test fixture).
- `modules/home/users/crs58/default.nix` (the `magnetite` target's source).
- `modules/machines/nixos/magnetite/omnigraph/server.policy.yaml`, `examples.policy.yaml`, `modules/checks/omnigraph-cluster-actor-policy.nix`, `modules/checks/machines.nix`.
- `vars/shared/crs58-omnigraph-token/` (generated, encrypted to the five hosts and the person).
- `packages/docs/src/content/docs/development/operations/omnigraph.md`.
- magnetite, then stibnite, pyrite, argentum and rosegold by their usual deploys, and one `cluster apply` on magnetite.
