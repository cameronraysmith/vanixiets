## ADDED Requirements

### Requirement: The per-role node image is built from the fleet disko layout and labelled by its closure

There SHALL be derivations `cryolite-server-image` and `cryolite-agent-image` producing raw disk images of the two machine configurations with the disko layout the fleet's installs use, and a label function mapping each image to `caph-image-name=cryolite-<role>-<closure-hash-prefix>`.
The label SHALL be a pure function of the closure, and the image SHALL contain no T0 private material.

**Reason**: `checks.k8s-capi-render-cryolite` can then compare the rendered `imageName` with the label without building the image.
**Evidence**: T1 traceability for ADR-009 D9.6, D9.16 and ADR-010 D10.4, in `modules/kubernetes/hetzner/{image,snapshot}.nix`, with `checks.k8s-closure-secret-free-cryolite` of `k3s-nixos-vm-tests`; non-vacuity: the scenario below.

#### Scenario: The label drifts from the CR

- **WHEN** the label function changes and the rendered tree is not re-rendered
- **THEN** `checks.k8s-capi-render-cryolite` fails on `imageName`

### Requirement: Snapshot publishing is an idempotent effect that hides the throwaway server

`apps.<system>.k8s.hetzner-snapshot-publish` SHALL, for each role, create a throwaway server (M4) in rescue mode, write the image, snapshot it with the label, and delete the server.
It SHALL exit 0 without creating a server when a snapshot with that label exists, and SHALL refuse a label whose closure is not in the repository's current evaluation.
No CR, golden or file of the cluster branch SHALL reference the throwaway server.

**Relies on**: world assumption A19.
**Evidence**: E for ADR-009 D9.16, R9.9; non-vacuity: the scenarios below.

#### Scenario: The label already exists

- **WHEN** the effect runs twice for the same closure
- **THEN** the second run creates no server, `hcloud image list` shows one snapshot per role for that label, and the second transcript records the early exit

#### Scenario: The throwaway server survives

- **WHEN** the effect's delete step fails
- **THEN** the effect exits non-zero naming the server id, and the S4 runbook stops until `hcloud server list` shows no M4

### Requirement: Two snapshots are kept for each role

After a successful publication the effect SHALL delete the snapshots of older labels for the same role beyond the newest two.

**Reason**: a rollout or a rollback references the previous image until every `Machine` has been replaced.

#### Scenario: A third revision is published

- **WHEN** a third label is published for a role
- **THEN** the oldest snapshot of that role is deleted and the two newest remain

### Requirement: Every Hetzner-billing effect is gated on a per-revision spend approval

Every `apps.k8s.*` effect that calls the Hetzner Cloud API SHALL read `VANIXIETS_HETZNER_SPEND_APPROVED` before its first API call, SHALL exit non-zero naming the flake revision it is about to act on when the variable is unset or differs from that revision, and SHALL otherwise record the released revision in its transcript.
Nothing else SHALL release a revision: no merged pull request, no green stage, no approval for an earlier revision.

**Evidence**: ADR-009 D9.19, with a review rule and the PR body as witness; non-vacuity: the two scenarios below.

#### Scenario: An effect is run without the released revision

- **WHEN** `apps.k8s.hetzner-snapshot-publish` is run with `VANIXIETS_HETZNER_SPEND_APPROVED` unset, or set to a revision other than the one the effect's closure carries
- **THEN** the effect exits non-zero before any Hetzner Cloud API call, and its message names the expected revision

#### Scenario: An effect skips the gate

- **WHEN** one Hetzner-calling effect is edited to omit the gate read and `checks.k8s-spend-gate-cryolite` is rebuilt
- **THEN** the regulator fails naming that effect

### Requirement: Everything that bills is listed and the gate is tested

Each S4 task that bills SHALL carry a `[bills Hetzner]` marker and a cost line in `tasks.md`, and the billing surface SHALL be listed in `docs/notes/development/kubernetes/cryolite-charter.md`.
A check, `checks.k8s-spend-gate-cryolite`, SHALL run each Hetzner-calling effect's dry run with the variable unset, with a wrong revision and with the matching one, and SHALL fail if a refusal does not come before the first API call or if the plan lists an action the task table does not.

**Evidence**: T1 integrity (KVM-free) for ADR-009 D9.19.

#### Scenario: An effect plans an unlisted action

- **WHEN** an effect's dry run with the matching revision plans a Hetzner action that no S4 task lists
- **THEN** the check fails naming the action

### Requirement: One deployment uses exactly the machines M1–M6 and no Clan-managed node

The S4 runbook SHALL involve only the machines M1 to M6 and the CAPH-created load balancer, and SHALL record every host contacted.
Terranix, nixos-anywhere, and `clan machines install` SHALL NOT touch M5 or M6, and the Clan inventory SHALL have no `cryolite-*` machine.
M3 SHALL be deleted after the pivot and M4 after each snapshot.

**Commentary**: M1 is stibnite, M2 the Linux builder, M3 the k3d management cluster on stibnite, M4 the Hetzner throwaway server, M5 and M6 the Hetzner k3s server and agent.
**Evidence**: interface (runbook review; ADR-010 D10.3, D10.5, R10.5, E); non-vacuity: the scenario below.

#### Scenario: A node is installed by hand

- **WHEN** a node reachable at a Hetzner address for `cryolite` was created by anything other than CAPH from the labelled snapshot
- **THEN** CAPH cannot manage it, the runbook records the violation, and the node is deleted before the stage completes

### Requirement: The first server boots with the pre-provisioned T0 identity

After M5 is `Ready`, the fingerprint of `/var/lib/rancher/k3s/server/tls/server-ca.crt` on M5 SHALL equal the Clan vars value under `secrets/clusters/cryolite/`, the host certificates of M5 and M6 SHALL verify under the T0 SSH CA, Flux's first `Kustomization` SHALL be `Ready=True` at the newest commit of the signed cluster branch, and no object in the management cluster SHALL carry a T0 value inline.

**Evidence**: E for ADR-010 R10.6, F10.1; non-vacuity: the scenario below.

#### Scenario: The provider generated its own CA

- **WHEN** the CA `Secret`s were not pre-created before the `Cluster` was applied
- **THEN** the fingerprint differs from the Clan vars value, the check fails, and the cluster is deleted and recreated with the T0 Secrets present

### Requirement: A flake bump rolls a node into a new identity and the repository stays identity-free

Bumping the flake revision, republishing the snapshots, and applying the re-rendered tree SHALL cause CAPH to replace a node with a `Machine` whose name, SSH host key, and `network.cilium.io/wg-pub-key` differ from the replaced node's, SHALL leave no object of the replaced node in either cluster, and SHALL leave `checks.k8s-node-identity-free-cryolite` passing.

**Evidence**: E for ADR-009 D9.6 and ADR-010 D10.1, D10.6; non-vacuity: the scenario below.

#### Scenario: A node's identity was recorded somewhere

- **WHEN** any repository file, inventory entry, or Secret is found to reference the replaced node's name or key after the roll
- **THEN** `checks.k8s-node-identity-free-cryolite` fails naming it, and the reference is removed before the stage completes

### Requirement: First-deploy administrative access needs no overlay

Until S4b, administrative access to `cryolite` SHALL be the CAPH load balancer's `controlPlaneEndpoint` for the API server and the nodes' public addresses for SSH under the T0 SSH CA; the runbook SHALL NOT add a node to ZeroTier, Yggdrasil, or any Clan `wireguard` instance, and `clan/inventory/k8s-wireguard.nix` SHALL NOT exist in S4.

**Evidence**: interface (runbook review; ADR-009 D9.15); non-vacuity: the scenario below.

#### Scenario: A node joins an overlay

- **WHEN** a k3s node appears as a peer on the ZeroTier controller or in any Clan `wireguard` instance during S4
- **THEN** the runbook records the violation and the peer is removed before the stage completes

### Requirement: Disaster recovery is etcd-S3 plus the L0 set

The server node SHALL take `--etcd-s3` snapshots with credentials from the T0 set to a bucket that Terranix declares for the fleet and that outlives the cluster.
Recovery SHALL be: rebuild M3 from L0, restore the snapshot on a fresh M5, re-pivot; afterwards Flux goes on from the cluster branch.
A rehearsal SHALL be a separately approved action after S4 and is not part of this change's tasks.

**Commentary**: the bucket is Hetzner Object Storage in the L0 token's project, declared through the `hcloud` Terraform provider or, if that has no bucket resource, through the `aws` or `minio` provider against Hetzner's S3 endpoint (ADR-010 D10.8).
**Evidence**: E (deferred rehearsal; ADR-010 D10.7, R10.g); non-vacuity: the scenario below.

#### Scenario: No snapshot exists

- **WHEN** the bucket lists no snapshot for `cryolite` one interval after S4.7 completes
- **THEN** the etcd-S3 configuration is wrong and S4 is not complete
