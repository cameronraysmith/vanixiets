<!--
Raw capture of the decision chain for this change.
No interactive brainstorming session ran. The scope was settled from the den/gen/clan review under
logs/den-clan-review-20261128/ (DETERMINATION.md and the per-option and refutation reports cited
below), which concluded that den is not adopted now and that the remaining gains are a narrow set of
role-membership derivations, data moves, one deletion, one deduplication, and keying named modules.
Every file:line below was read in the working tree while this change was drafted; paths are relative
to the repository root.
-->

# Brainstorm: key every named module and derive clan role membership from the registry

## Background

The review in `logs/den-clan-review-20261128/` compared adopting den (with or without gen) against keeping the current split: the typed registry `flake.fleet.hosts` and its relations own fleet facts, clan-core instantiates and deploys, and hosts compose named `flake.modules.<class>.<name>` modules.
Its determination keeps that split and names what is left to do inside it.
Two of the review's findings shape this change more than the others:

- Identity dedup is the one module-system gain den would bring that this repository does not already have in general form (`R2.md` §3). `flake.lib.exportAs` (`modules/lib/export-as.nix`) keys a module only where an author remembered to call it, and flake-parts gives every other named module no key (`extras/modules.nix`, its own `# TODO: set key?`).
- Of the 11 hand-written clan role sites, 6 can only be written by naming the host (`R1.md`). Only three memberships follow from registry facts (wifi, p2p-ssh-iroh, the zerotier controller), one moves into attachment data (omnigraph-access clients), one is deleted (openclaw), and one value is written three times (the omnigent domain). `R5.md` §1 adds that deriving omnigraph-access clients from the attachment relation would turn the `strangers` clause of `flake.lib.omnigraphAccess.problems` into a tautology.

## Q1: Where can a key be given to every named module, in one place?

- flake-parts declares `options.flake.modules` in `extras/modules.nix` (flake-parts `ea2630b7`) with `type = lazyAttrsOf (lazyAttrsOf deferredModule)` and an `apply` that wraps each value in a function module `{ ... }: { _class; _file = "<flake>#modules.<class>.<name>"; imports = [ module ]; }`. The wrapper carries no `key`, so the module system keys it by its import path.
- The repository enables that declaration in one line: `modules/flake-parts.nix` imports `inputs.flake-parts.flakeModules.modules`.
- A second declaration cannot add an `apply`: the module system rejects an option declared twice with `apply`. A second declaration with a merging type cannot see the attribute name either.
- So the one place is the declaration itself. Decision: replace the upstream import with a first-party flake-parts module that declares `flake.modules` exactly as upstream does, except that the wrapper also sets `key = "vanixiets/<class>/<name>"`. Adding an attribute to the existing wrapper adds no import level, so no list option is reordered (the reason `exportAs` sets its key on the module itself rather than wrapping it).
- clan-core imports `flake-parts.flakeModules.modules` only inside its own `flake.nix`, not in a flake module this repository imports, so no second declaration reaches this flake.

## Q2: Does a key collapse anything that should stay apart?

- Measured on magnetite's `graph` (`nixosConfigurations.magnetite.graph`): three named modules are reached on more than one path. `secrets` (12 paths) is keyed by `exportAs`; `node-exporter-textfile` (3 paths) carries a hand-written key. `ntfy-alerter` (2 paths: the clan service and magnetite's host module) is unkeyed and is applied twice today, which doubles a list: `vanixiets.secrets.ntfy-alerter.runtimeInputs` is `[ ntfy-sh ntfy-sh ]`.
- The generator's script does not reach magnetite's toplevel closure (`nix-store -qR` of the toplevel drv names only the deployed secret file), so applying it once is expected to leave the toplevel unchanged. The per-step spot check confirms or refutes that.
- Applying one `(class, name)` value twice is never intended: a module declaring options would fail, and one setting lists duplicates them. Collapsing is the invariant this change wants, not a hazard.
- Key strings cannot collide: the automatic key carries a class segment (`vanixiets/nixos/…`), `exportAs` keys do not (`vanixiets/jq`, `vanixiets/git?full=true`), and the hand-written keys use other names (`vanixiets/node-exporter-textfile`, `vanixiets/*-home-module`).
- `disabledModules` names no `flake.modules` value: the two uses are a key literal in `modules/checks/validation.nix` and a path in pyrite's host module.

## Q3: Does `exportAs` survive?

- Yes. A module exported under several names (`terminal` and `jq`) is one value under two names; the automatic key is per name, so the two names would still apply it twice. `exportAs` gives the shared value one key across names, which is a different fact.
- Subsuming it would mean having the aggregate import the part by reference. That adds an import level and reorders list options; the compose-hosts change measured exactly that change in the claude-sandbox and ubuntu homes. Rejected.
- The hand-written inner keys stay. Each needs its own review of whether its value is also reached outside its named export; none is required for this change.

## Q4: How is the restated clan rule held to clan's own resolution?

- `flake.lib.inventoryMembersIn` restates clan-core's rule so readers need not force clan (`modules/lib/inventory-members.nix`). Its only test is a literal fixture, so a clan update could make it drift silently (`O1.md`, M score).
- clan-core resolves roles in `modules/clan/distributed-services.nix:46` through `clanLib.inventory.resolveTags` (`lib/inventory/default.nix:15`), and exposes the result as `flake.clan._services.allServices.<input>-<module>.instances.<instance>.roles.<role>.machines`.
- Forcing that for the whole fleet costs about 0.16 s (`F2.md`, M3a and M3c).
- Decision: one judge check on x86_64-linux comparing the two for every inventory instance and role, with mutated fixtures that must each produce one mismatch, so a comparator that always agrees fails.

## Q5: Which memberships become derived, and which stay named?

From `R1.md`, re-read against the source:

- wifi: `class == "nixos"` and tag `laptop` → `[ pyrite ]` today (evaluated). The darwin laptops are excluded by class.
- p2p-ssh-iroh server: `class == "nixos"` and `cloud == null` → `[ pyrite ]` (evaluated). It states a real fact: no provider console to fall back on.
- zerotier controller: `roles.controller.tags.controller` → `[ cinnabar ]`; the tag already has one meaning (fleet-host-registry-interface "An inventory tag has one meaning across hosts").
- Services with vars need the `enrolled` guard tincr already uses (`R5.md` §4): a derived member without `sops/machines/<name>` fails at deploy, not at evaluation. wifi (shared vars) and iroh (a per-machine generator) take it; the controller is selected by a tag on one enrolled host.
- Named on purpose: hermes, omnigraph server, omnigent server, otel ingress and the nix-builders dispatchers (and the builders list, which `R1.md` would move into a per-host builder record; that move is not part of this change).

## Q6: What does openclaw leave behind?

- The instance (`modules/clan/inventory/services/openclaw.nix`, `enable = false`), the clan service `modules/clan/services/openclaw/` (module and README), the overlay `modules/nixpkgs/overlays/openclaw.nix` and its `"openclaw"` entry in `modules/nixpkgs/compose.nix`'s `overlayOrder`, and the encrypted vars of its four generators under `vars/per-machine/cinnabar/` (`clawdbot-claude-oauth`, `clawdbot-gateway-token`, `clawdbot-zai-coding-api`, `matrix-password-clawd`).
- Comments that name it as a peer: `modules/machines/nixos/cinnabar/matrix.nix:21`, `modules/nixpkgs/base-defaults.nix:26`, `modules/clan/inventory/services/hermes-agent.nix:36`, `modules/clan/services/hermes-agent/flake-module.nix:75,538`.
- The committed topology (`packages/docs/diagrams/topology/`) lists `openclaw/default` on cinnabar and is regenerated.
- The `clawd` account on cinnabar's homeserver is runtime state; removing the repository's declarations does not deregister it.

## Q7: Where is the omnigent domain written once?

- Three copies: the server role setting (`modules/clan/inventory/services/omnigent.nix:62`), the obligation's `serverDomains` (`modules/lib/omnigent-fleet-obligations.nix:23-25`) and the public ingress fact (`modules/lib/topology-facts.nix:66-68`).
- Decision: `flake.lib.omnigentDomain`, defined beside the role that uses it, as `flake.lib.matrixServerName` is defined beside the homeserver. The obligation keeps its host key literal and reads the value, so it still proves that the clan service carries the declared domain into the server's `services.omnigent.domain`; it no longer catches a typo in one of two copies, because there is one copy.

## Q8: The worker uid table

- `modules/clan/inventory/services/users/omnigent-workers.nix:6-15` names magnetite and pyrite and each worker account's uid, which repeats the worker relation's NixOS hosts (`modules/lib/fleet-workers.nix`).
- The uids themselves are not derivable: they are each host's existing allocations in `/var/lib/nixos/uid-map`. So the uid moves into the relation's per-host record, and the accounts are generated from the relation.
- stibnite's darwin worker account (uid and gid 551, `knownUsers`) is declared in stibnite's host module with darwin bookkeeping; it stays there.

## Q9: The omnigraph-access client list and the judge that would lose its evidence

- No existing field reproduces the client set: "has a cameron or crs58 attachment" adds cinnabar, electrum, galena, scheelite and blackphos; `primary || admin` adds blackphos and drops magnetite (`R1.md` site 6). blackphos is excluded on purpose (`modules/clan/inventory/services/omnigraph-access.nix:2-4`).
- Decision: a per-attachment boolean, set on the five attachments that receive the token, and the client role computed from it.
- Once clients are computed from attachments of the person, `strangers = clients − hostsOfPerson person` is empty by construction (`R5.md` §1).
- What still carries independent evidence: the flag is written on an attachment, and the person is written on the instance. A flag on an attachment of a person no instance names is dropped silently by the derivation, so the token never reaches that home. Decision: the `problems` clause becomes "every flagged attachment belongs to the person of an omnigraph-access instance". The per-host obligation already fails a client whose home lacks `programs.omnigraph.enable` or reads another source, and that evidence is untouched.
- Considered and rejected: comparing the server policy's people with the attachment set (the policy is per person, not per host, and would not catch a flag on the wrong account); re-checking `programs.omnigraph.enable` in `problems` (it reads evaluated home configuration, which `problems` deliberately does not, and `failures` already does it per host).

## Q10: Self-declared `enable` flags that every importer sets

- mergify: `programs.mergify.enable` is declared in `modules/home/development/mergify.nix:17-18` and set `mkDefault true` by the module itself; nothing sets it false. One reader: `modules/checks/omnigent-workers.nix:160`.
- dnscrypt-proxy: `services.localDnscryptProxy.enable` is declared in `modules/system/dnscrypt-proxy.nix:128`; its importers are the four darwin hosts (through `darwin-workstation`) and pyrite, and all five set it true.
- fleet-services-trust: declared in `modules/darwin/fleet-services-trust.nix:20`; imported on all four darwin hosts but set true only on stibnite and blackphos, so it is a real per-host decision. Kept.
- k3s-server: declared in `modules/nixos/k3s-server/default.nix:34`; imported by nothing (the open k3s-nixos-vm-tests change records the same). "Every importer sets it" is vacuous, and that change owns the module's next shape. Kept.
- host-composition-interface's requirement "Importing a module is the decision" currently says these four are kept; it was a non-goal of the compose-hosts change, not a reasoned exception. The requirement changes with this change.
- The other first-party `mkEnableOption`s under `modules/` (about 20) are classified at apply by the same rule.

## Q11: How is the stack accepted?

- Every step is expected to leave every host and home derivation identical.
- Per step, a before/after spot check of `system.build.toplevel.drvPath` for the hosts the step touches, read through `git+file://…?rev=` so only committed trees are compared.
- Once for the whole stack, one `drv-diff` from main to the stack tip, with an allow-list naming only checks expected to change. Six full comparisons (about 17 minutes each) would add no evidence the spot checks and the one stack-wide comparison do not give.
