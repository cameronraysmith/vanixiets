<!--
Raw capture. This change was explored by an agent from three research reports,
the repository, Namespace's and herdr's published documentation, and decisions
the person and a reviewer relayed through the dispatching session; there was no
interactive brainstorming session. Decisions the person or reviewer made are
marked as such; everything else is open and is repeated, with a recommendation,
in design.md's Open Questions.
-->

# Burst compute nodes attached over SSH: exploration log

## Background

The person wants extra compute on demand: a Linux machine at Namespace (namespace.so) that is ready almost at once with Nix and their agent environment already in place, which they attach to from their Mac with `herdr --remote <ssh-target>` (herdr 0.9.5).
Omnigent is left out at first; the design must let omnigent, or another portal, replace herdr later without changing what a node is.
Nothing is created at Namespace by this change: it holds planning artifacts only.

The repository already has a hosted-sandbox seam:

- `modules/home/sandbox/default.nix`, the `sandbox` home aggregate for a container with no systemd user manager: secrets decrypted only into a tmpfs `sopsDir` under `/dev/shm`, a `session-env.sh` that seeds `SOPS_AGE_KEY` there and runs sops-nix's install, a bootstrap report.
- `flake.lib.sandboxSetupProfiles` (`modules/apps/sandbox-setup.nix`), one entry per profile the substitute-only `sandbox-setup` app activates from `main`'s newest published closure.
- Two profiles: `claude-sandbox` (root, with its own sops file `secrets/home-manager/users/claude-sandbox/secrets.yaml`, its own age anchor `claude-sandbox-user` in `.sops.yaml`, the key pasted into the cloud environment's `SOPS_AGE_KEY` setting, classed as a runner anchor in `checks.x86_64-linux.sops-correspondence`) and `antigravity` (unprivileged, no secrets, no signing key).
- `scripts/sandbox-bootstrap.sh` and `.agents/environment.json`, the pre-Nix install step for platforms that run a repository command.

## Inputs read

- Report on omnigent's launcher (`SandboxHostLauncher` in `omnigent/onboarding/sandboxes/base.py`, unchanged between the fleet's 0.24.0 wheel and upstream head `f93b1e52`): a server-side class with `prepare`, `provision`, `start_host`, optional `terminate`, `keep_alive`, `stop`/`resume`; one sandbox per session; the server mints a per-launch token; no SSH-host provider type.
- Report on Namespace: devboxes (unprivileged `devbox` uid 1001, persistent disk with a snapshot per stop, idle stop 15 minutes that CPU load does not prevent, per-plan count and duration caps, vault secrets injected as environment variables at start) versus `nsc create` instances (root, explicit deadline with `nsc extend`, vCPU caps, `--volume cache|persistent:tag:mount:size`, documented Nix install); Namespace's built-in Tailscale integration is federation with Tailscale's hosted control server only.
- Report on headscale: the repository records it only as the fallback if the tincr cutover is rejected (`openspec/changes/migrate-mesh-to-tincr/design.md` line 44 and D18 at 279-282); no clan service exists anywhere; burst use would be a new purpose needing its own change.
- Namespace docs read on 2026-12-05: cache volumes (`architecture/storage/cache-volumes.md`), `nsc create` (`reference/cli/create.md`), SSH (`architecture/compute/ssh-remote-display.md`, `devbox/ssh.md`, `reference/devbox-cli/configure-ssh.md`), persistence (`devbox/persistence.md`), storage SDK (`reference/typescript-sdk/compute/storage.md`), pricing; `nsc vault --help` and `nsc vault add --help` locally.
- herdr 0.9.5: `herdr --help`, `herdr --default-config`, and the v0.9.5 documentation (`persistence-remote.mdx`, `connecting-machines.mdx`, `llms-full.txt`).
- omp at the shared reference copy `can1357/oh-my-pi@142a6b685f` (2026-12-05): `docs/provider-quirks.md` (Anthropic 1-year login), `packages/ai/src/registry/hooks/env.ts`, `packages/coding-agent/src/config/resolve-config-value.ts`.
- `modules/clan/services/nix-builders/flake-module.nix`, its inventory instance, and `Mic92/nix-grpc-store@576c2ad` README §Trust model and §Access control.
- `openspec/changes/track-secret-rotation/` (CAM-147; no task done yet; `datedBatches.post-quantum-readers` declared with `date = null`).
- `modules/clan/services/tincr/README.md` §Trust boundary; `modules/clan/services/omnigent/README.md` on selected static credentials and non-rotating grants.

## Q1. What is a node, independent of the portal?

Agreed with the reviewer before this exploration and restated here unchanged.
Two layers.
The node contract: reachable by SSH under a name; host identity established without trust on first use; the profile realised before start (prebuilt image or resumed disk), not installed at boot; credentials delivered at start to a memory-backed path, never baked into an image and never written to a disk that resumes; an expiry or idle stop the platform enforces; created or resumed by one command.
Portals are thin adapters over that contract: herdr over SSH now; an omnigent launcher later over the same path, reading the same policy value.

Placement, agreed: the profile is a `flake.users` entry on the hosted-sandbox seam, interactive, holding no fleet secret; the policy is one literal in `flake.lib` (machine shape, lifetime, idle stop, image or disk, name pattern) read by everything else; the create command is a package in `pkgs/by-name` with an app and a `just` recipe, run by the person under their own Namespace login; the person's side is an SSH client block generated from the same value (no agent forwarding, no X11, `StrictHostKeyChecking yes`, its own known-hosts file, a dedicated identity with `IdentitiesOnly`); no mesh membership; a NixOS configuration only if the platform boots custom images, and then as an image package outside `nixosConfigurations`, the registry and the clan inventory.
Host identity: either the platform's own SSH path, or a host certificate signed at creation by an SSH authority kept for burst nodes only, never the fleet's.
A resumed disk also resumes whatever an injected agent left: rebuild from the clean image on a schedule or per task, and run the cached sandbox setup at each resume.

Finding on the profile's composition: the agreed text says "the ai aggregate with herdr and omp", but `homeManager.ai` is not the right unit as it stands.
claude-sandbox's `meta.nix` records that `ai` "assumes macOS paths, installs Claude Code, and declares sops secrets for MCP servers and wrappers", and herdr is not in it: herdr is its own aggregate, `homeManager.herdr` (`modules/home/herdr/`).
omp exists standalone as `homeManager.omp` (`modules/home/ai/omp/default.nix:612`), which the omnigent worker already imports.
So the profile takes `herdr`, `omp` and Claude Code's module rather than the whole `ai` aggregate, unless evaluating `ai` in a Linux home with no secrets proves clean; that is open.

## Q2. Does any platform here boot a custom NixOS image?

Neither does, on the evidence.
`nsc create` boots Namespace's own image; its `experimental.disks` attaches flattened container images under `/disk/<name>` but does not boot them.
Devbox custom images are built from a Dockerfile (`devbox image build`) and run as Namespace's VM with that filesystem; nothing documents booting a NixOS system closure.
So the node gets a home-manager profile, not a NixOS configuration, and the conditional image package is not built; if a later platform boots custom images, the agreed placement applies.

## Q3. Devbox or plain instance?

Open; decided by measurement.
The criteria, from the reports and the docs:

| criterion | devbox | `nsc create` instance |
|---|---|---|
| time from command to an attachable herdr session, cold | unpublished ("start in seconds") | unpublished |
| time, resumed | resume from the latest snapshot; unpublished | no resume; a persistent volume or cache volume is the only carry-over |
| what a stop keeps | the whole disk, snapshotted per stop; storage $0.20/GB-month of used data | nothing unless a volume is attached |
| idle rule for an attached but quiet session | stops after 15 minutes idle; CPU load does not count; an open SSH connection keeps it awake while open (`devbox/ssh.md` table); whether herdr's SSH through the devbox tunnel counts is not documented | no idle stop; an explicit deadline (`--duration`, `nsc extend`) |
| root and systemd | unprivileged `devbox` uid 1001; sudo in the builtin image undocumented; systemd undocumented | root; Namespace's Nix guide starts `nix-daemon` with `nohup`, implying no systemd init |
| credential on the person's Mac | a devbox CLI login, a full user credential, readable by any agent running as the person | an `nsc` login, or a token scoped by `nsc token create --grant` with expiry; also readable by the person's agents |
| price, 4 vCPU 8 GB | $0.004/min (size S) | $0.004/min prepaid, $0.006 overage |
| caps | 3 per user, 30 per workspace on Team, stopped ones counted; max duration 3 to 24 h by plan | vCPU caps (Team 64) |

The person approved one paid test machine of each kind for an hour or two (decision recorded below); the measurement is a runbook the person runs under their own login.

## Q4. Where does `/nix` come from, and can a reattachable volume serve it?

The person asked whether a disk volume that detaches and reattaches, as used for CI, would give an ephemerally reattachable Nix store ready at once, scaling to many machines.

What exists in this repository: nothing.
`rg -n -i 'nscloud|namespace|cache-volume|nsc '` over `.github`, `modules`, `docs` and `packages/docs` finds only the vendored Namespace skills, the `preferences-namespace-cli` skill, and crs58's read-only `nsc` token file; no workflow uses Namespace runners or cache volumes (CI is nixbot on magnetite).
Whether the person's other work uses them is not visible from here.

What a volume is, from Namespace's docs:

- A cache volume is identified by a tag. Each instance that requests it gets its own private fork of the most recent committed generation it holds on its node; a clean exit (main process exit 0) commits the instance's state as a new generation; failed instances' writes are discarded; last write wins; a node may fork a stale generation; size is a minimum that grows; usage is billed as snapshot GB-hours while attached ($0.002/GB-hr) plus storage per requested GB-day ($0.0048). Many instances may hold it at once, each with its own copy.
- Restricting which writers commit (`nscloud-cache-allow-commit-from-default`) is documented for GitHub runner labels only; nothing documents it for `nsc create`.
- A persistent volume is a block volume with its own identity, site and `attachedTo`; whether two machines can attach one is not documented.
- A devbox's own disk persists per devbox, snapshotted per stop; it is not shared.

Options for `/nix`:

1. Prebuilt image with `/nix` and the profile baked in by a build step that runs no agent code.
2. The devbox's own persistent disk, carried across stops.
3. A cache volume mounted at `/nix` (or a store overlay), forked per machine.
4. No volume: substitute the profile's closure from the public caches at start (what `sandbox-setup` does today for claude-sandbox in about 80 s: 46-48 s evaluating, 21-29 s fetching, 3 s activating, measured 2026-11-22).

N machines at once: (1) gives every machine the same clean store at once; (3) gives each a fork, which is the right shape for scale, but the fork is of whatever the last cleanly exiting machine wrote; (4) scales with the cache's bandwidth.
Refresh when the profile changes: (1) rebuild and re-register the image; (3) the next writer's realise adds the new closure; (4) automatic, by evaluating `main`.

Integrity: a store volume committed by an agent-run machine and attached to the next carries whatever that machine put in it: a modified store path (store paths are not re-verified on read), a planted `~/.nix-profile` link, a poisoned Nix database.
What makes a reattached store trustworthy: a volume generation written only by a clean build step that runs no agent code, attached read-only or as a discarded fork that never commits from an agent-run machine, and checked against signed cache paths (`nix store verify --sigs-needed 1` with the fleet's and cache.nixos.org's keys) before activation.
What does not: Namespace's "last clean exit commits" rule, because an agent-run node exits cleanly as easily as a build step; a cache tag name, because any instance in the workspace may request any tag; a profile activation, because activation trusts the store it activates from.
Since commit-by-writer control is undocumented for instances, the safe shape for (3) is a dedicated tag written by a build-only instance and attached by agent nodes as a fork whose main process never exits 0 into a commit, which the measurement must confirm is controllable (for instance by ending agent nodes by deadline rather than by clean exit) before it is relied on.

## Q5. How do secrets reach the node?

The person asked whether Namespace's built-in secrets should deliver a SOPS age key that can decrypt only what the node needs, as claude-sandbox does.

How claude-sandbox does it: its age key is the private half of the `claude-sandbox-user` anchor, pasted by the person into the cloud environment's `SOPS_AGE_KEY` setting; the anchor is a reader only of the `secrets/home-manager/users/claude-sandbox/.*\.yaml$` rule (with `admin` and `admin-user`); `checks.x86_64-linux.sops-correspondence` fails any file whose recipients differ from its first matching rule's anchors and classes `claude-sandbox-user` as a runner anchor; the session hook seeds the key into `/dev/shm/claude-sandbox-sops/age/keys.txt` and sops-nix decrypts into the same tmpfs.
The correspondence check does not by itself stop the anchor being added to a second rule; it checks files against rules. "Only that file" is therefore enforced by the rule list plus review today, and a one-rule assertion for runner anchors would make it mechanical.

Three ways to deliver the node's secrets:

| | (a) node-only sops file, age key from Namespace's secrets | (b) create command copies files over the verified SSH session | (c) Namespace secrets hold each value |
|---|---|---|---|
| at rest | ciphertext in the public repository (history forever); one age key in Namespace's vault | values in the person's store on the Mac (Bitwarden or a local sops file) | every value in Namespace's vault |
| readable by agents on the Mac | no, unless the person's own key or Bitwarden session is reachable to them | yes, at copy time the values pass through a process the person runs, and the create command needs them readable | no |
| readable by agents on the node | everything in the file, by design | everything copied | everything injected |
| readable by Namespace | the key, hence every value in the file | the values only in the node's memory | every value |
| rotation | a value: edit the file, commit; the key: new anchor, re-encrypt one file, replace the vault value, rotate every value the old key could read | a value: replace at the source | a value: replace in the vault |
| survives a stop | the key is re-injected at each start; decrypted files live in `/dev/shm` and do not survive | nothing; the next start needs the Mac again | values re-injected at each start |
| resuming-disk rule | holds if the key is seeded only to tmpfs and the platform injects it without writing it to the disk | holds if the copy targets tmpfs | holds if injection does not write to disk (undocumented) |
| public repository | ciphertext readable by anyone who ever holds the node key or a co-reader key | nothing | nothing |
| starts without the Mac | yes | no | yes |

Model access: the person approved their one-year Anthropic token as the node's model login (decision below); other providers by API key with spend limits.

## Q6. Does attaching need an overlay network? Is there a reason for headscale?

Attaching needs none: the Mac reaches the node over SSH through Namespace's endpoint or the platform's tunnel.

Examined in turn:

- Reach from the node into the fleet (telemetry to magnetite's receiver, the fleet deployer at `cinnabar.zt`, remote builders on port 50051): nothing in the node contract needs it. Telemetry from a node is not a requirement here; the binary caches are public.
- Reach from the person's phone or another site to the node: SSH to Namespace's endpoint works from anywhere; no overlay is needed for that either.
- Namespace's Tailscale integration: works only with Tailscale's hosted control server (federation to `api.tailscale.com`, no login-server field); headscale does not implement workload identity federation (juanfont/headscale#3303). Using it would mean Tailscale's hosted service, which no record here proposes.
- An ACL-governed network for agent-run machines: a real property tincr cannot give (its trust boundary: members relay for one another; `StrictSubnets` binds an address to a key, not a person; the darwin module has no firewall options). It matters only once something needs reach; under this contract nothing does.
- The record: headscale is only D18's fallback of the tincr cutover, not built, and the reject branch (task 10.1) has not been taken.

The reviewer's test, adopted: a reason for any network exists only if something in the node contract needs reach that the Mac-to-node SSH path does not give.
If a later need arises (remote building, telemetry), compare in order: a single port forwarded over the existing SSH session; tincr with a pre-declared member; a separate headscale network.
Headscale, if it ever has a case, is its own change.

## Q7. Git and builds from the node

The person asked: once the node can push to GitHub, should it also build through Nix remote building, and with which secrets.

1. Build locally only, substituting from the public caches: no fleet credential; a compromised node can burn its own compute and nothing else.
2. Push branches to GitHub with a credential scoped to this repository and let nixbot build the pull request: a fine-grained token, a deploy key or a GitHub App installation; a compromised node can push branches and open pull requests; the default branch and `deploy`/`deploy-wave-*` are held by rulesets and gitea-mq, so its code reaches `main` only through checks and the merge queue, which the person authorizes.
3. Fleet hosts as remote builders: builders speak nix-grpc-store on port 50051, opened only on mesh interfaces, admitting any client certificate the one fleet authority `nix-grpc-ca` signed, mapped by CN; the module sets `trustClients = true` and grants `trusted` only to dispatcher CNs; nothing in the module revokes a certificate. nix-grpc-store's README states that `trusted` "allows everything, including the raw worker-protocol tunnel (`nix store add`, repair) and unsigned imports". So a node given a dispatcher certificate and mesh reach could put arbitrary unsigned paths into a builder's store, magnetite's included, where nixbot builds and the cache is served: that is a different and larger risk than asking for a build. A narrower grant exists upstream (`write`: signed imports and server-side builds only), which this fleet does not configure. Whether a path in magnetite's store reaches `cache.scientistexperience.net` without a nixbot build is not determined here.
4. Write to the binary cache: a niks3 push credential would let a node publish a path every fleet host and sandbox substitutes, keyed by the cache's signature; this is the largest blast radius.

Pushing to GitHub implies neither (3) nor (4): a push goes through review and the merge queue, a builder client does not.

## Decisions relayed from the person

- **Paid test machines approved**: one devbox and one instance at Namespace for an hour or two, run by the person under their own login from a runbook in the form the `guided-runbook-walkthrough` skill expects; agents still create nothing at Namespace (the fleet's token is read-only).
- **One-year Anthropic token approved** as the node's model login, on two conditions: (a) generated afresh for this purpose by a guided procedure the design works out (account, how produced, where first written, how it reaches its store without a session transcript or shell history, revocation and replacement, a rotation-registry entry with its expiry); (b) its store is an open choice between Namespace's own secrets holding the value and the sops route with one age key from Namespace's secrets.
- **Linear project**: Agent environment, because the burst node is a hosted agent sandbox on the same seam as `claude-sandbox-bootstrap`, which that project holds.

## Conditions relayed from the reviewer

- The age-key route is acceptable on claude-sandbox's terms if the design states that the key decrypts one file holding only what the node may hold, so everything in it counts as readable by any agent on the node; that the key reaches the node at start to a memory-backed path and is never written to a disk or volume that persists; and that the file and key follow `track-secret-rotation` (a registry entry; post-quantum-only readers from the first commit if that batch has started). Nothing secret goes on a store volume.
- Headscale: under the node contract nothing needs reach the SSH path does not give.

## What herdr's remote attach lets the node ask of the Mac

Read from herdr 0.9.5's documentation, not from its source:

- The node's herdr server owns the panes; the Mac's client draws the UI. The client runs SSH through a generated config that includes `~/.ssh/config` first and adds keepalives and a per-attach control socket; `[remote].manage_ssh_config = false` turns that off.
- Herdr does not enable agent forwarding; with `ForwardAgent yes` panes would inherit the agent through a stable address.
- If no compatible `herdr` is on the remote PATH (it checks Nix profile paths), an interactive attach offers to install one into `~/.local/bin`, copying the local binary or downloading from `herdr.dev/latest.json`; the profile carrying herdr avoids that.
- Client to node: the remote image-paste key (`ctrl+v` by default) copies a clipboard image from the Mac to a temp file on the node; dropping a file does the same. Text paste is ordinary terminal input.
- Node to Mac: Ctrl-click on an `http(s)` link in a pane opens it in the Mac's default browser (with `ui.mouse_capture = true`); link handlers and custom commands advertised by the server run on the server; `notification.show` on the node's socket API shows a notification, delivered by the client to the terminal or the Mac's notification service when `ui.toast.delivery` is `terminal` or `system` (default `off`); OSC 0/2 titles stop at herdr; mouse-copy writes the Mac clipboard on the person's gesture.
- Whether a pane's OSC 52 clipboard write reaches the Mac clipboard is not documented, and is to be read from herdr's source before anything relies on it either way.

## Undetermined, and what it blocks

- Whether Namespace's native SSH endpoint `ssh.<region>.namespace.so` terminates the SSH session (Namespace sees the stream) or forwards it to the instance's own sshd, and which host key it presents: decides the host-identity option.
- Whether a devbox's idle accounting counts herdr's SSH connection through `devbox configure-ssh`'s tunnel.
- Whether vault secrets can be injected into a bare `nsc create` instance (documented for devboxes and container env), and whether injection writes them to the instance's disk.
- Whether systemd runs and sudo is granted in a devbox.
- Whether two machines can attach one persistent volume, and whether an instance's cache-volume commit can be suppressed or restricted.
- Cold and resumed time to an attachable session, for both kinds.
- How the one-year Anthropic token is revoked before expiry, and whether omp accepts a `claude setup-token` value through `ANTHROPIC_OAUTH_TOKEN` (the env hook picks it up; end-to-end use is untested).
- Whether a path in magnetite's store can reach the binary cache without a nixbot build.
