## ADDED Requirements

### Requirement: A13 — The Nix build sandbox has no network, so every remote artifact a check needs is a build input

It is true of Nix's sandboxed builds, independent of what this fleet builds, that a derivation without a fixed output hash cannot open a network connection, so an image or a program that a test needs exists there only if it is an input of the build.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: A sandboxed derivation reaches the network

- **WHEN** a derivation without a fixed output hash, built under the fleet's sandbox settings, downloads anything
- **THEN** this assumption is void, and the `k3s-platform-vm-regulator` requirement `The runtime test needs no internet` loses its discharge

### Requirement: A15 — A Gateway becomes Programmed only once an address is assigned to it

It is true of Cilium's Gateway API controller, independent of what this fleet builds, that it sets `Programmed=True` on a Gateway only after the Service it generates has an address, and reports `AddressNotAssigned` until then.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

#### Scenario: A Gateway is Programmed with no address

- **WHEN** a Gateway reports `Programmed=True` while its generated Service has no address
- **THEN** this assumption is void, and the `k3s-platform-vm-regulator` requirement `Certificates and a Gateway address need no internet` loses the argument that a Programmed Gateway shows the address mechanism works

### Requirement: A741 — Kubernetes ends a pod and redirects its traffic at the same time, and the redirection finishes later

It is true of Kubernetes, independent of what this fleet builds, that it tells a pod to end and removes it from its Service at the same moment, that each node changes its forwarding rules afterwards on its own, and that until then new connections go to a program that may have stopped listening.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: 20 moves of one database between two k3s nodes on 23 December 2026, with k3s's own network and about 20 requests a second. The server's rules changed 0.19 to 1.29 seconds after the old pod was told to end. Ten moves without a wait lost 176 requests; ten moves with a wait of five seconds lost none.

#### Scenario: The redirection takes longer than the wait

- **WHEN** a node is observed to send a new connection to an old pod more than five seconds after the pod was told to end
- **THEN** this assumption no longer supports a wait of five seconds, and the `cluster-from-git` requirement `A program is replaced without losing requests` loses its discharge until the wait is measured again

### Requirement: A742 — Flux refuses a branch whose newest commit no listed key has signed

It is true of Flux's source-controller, independent of what this fleet builds, that `spec.verify.mode: HEAD` checks the signature of the branch's newest commit, not of those below it, against the public keys in the named Secret, and on failure reports `SourceVerified=False` and does not use that commit.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: read in source-controller's `docs/spec/v1/gitrepositories.md` and `internal/controller/gitrepository_controller.go` at `33eab0e` on 24 December 2026; PGP signatures, and SSH signatures since version 1.9.0. Not tried.

#### Scenario: An unsigned commit is applied

- **WHEN** a cluster whose `GitRepository` has `spec.verify` applies a branch whose newest commit carries no signature by a listed key
- **THEN** this assumption is void, and the `cluster-from-git` requirement `A real cluster accepts signed commits only` loses its discharge

### Requirement: A743 — k3s applies the files in its manifests directory when the server starts

It is true of k3s, independent of what this fleet builds, that a server applies every file in `/var/lib/rancher/k3s/server/manifests` to the cluster at start, without a command from a person.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: Flux came up from that directory in a trial with three virtual machines on 23 December 2026.

#### Scenario: A file in the directory is not applied

- **WHEN** a k3s server has started and an object from that directory is absent from the cluster without an error in k3s's log
- **THEN** this assumption is void, and the `cluster-from-git` requirement `NixOS installs Flux at boot` loses its discharge

### Requirement: A744 — The fleet's binary cache deletes a closure 30 days after its last reference unless it is pinned

It is true of niks3, the software of the fleet's binary cache, that its cleanup deletes closures older than a set age, 30 days by default, and keeps a closure that a pin names.
Any requirement whose discharge depends on this fact SHALL name it explicitly, and SHALL be treated as losing its discharge once this assumption's violation condition below is observed.

**Evidence**: niks3's NixOS module (`gc.enable` on by default, `gc.olderThan` `720h`); `modules/nixos/niks3.nix` sets neither.

#### Scenario: A pinned closure is deleted, or cleanup stops

- **WHEN** the cache no longer serves a path of a pinned closure, or its cleanup is switched off
- **THEN** this assumption is void; in the first case the `cluster-from-git` requirement `A program is in the cache before the commit that names it` loses its discharge, in the second only its reason for pinning

### Requirement: Designations for clusters

The terms below SHALL be read as designated here wherever this change's requirements use them.

| Term | Designation |
|---|---|
| cluster | machines that run one Kubernetes together; each is a node, and a server also runs the cluster's control |
| new cluster | any cluster described in `modules/clusters/`, among them its `local`; the older `local` and `local-k3d` in `kubernetes/clusters/` are not |
| real cluster | a new cluster that no test makes and throws away |

#### Scenario: A cluster term is used in another sense

- **WHEN** a requirement of this change uses one of these terms for something its row does not describe
- **THEN** the requirement or the row is corrected before the change is archived

### Requirement: Designations for what a cluster runs

The terms below SHALL be read as designated here wherever this change's requirements use them.

| Term | Designation |
|---|---|
| cluster branch | the Git branch that a cluster's Flux follows |
| fixed store path | the full `/nix/store` path of one built output, which names exactly one version |
| ready-made image | a container image that someone else builds and publishes |

#### Scenario: A content term is used in another sense

- **WHEN** a requirement of this change uses one of these terms for something its row does not describe
- **THEN** the requirement or the row is corrected before the change is archived
