## ADDED Requirements

### Requirement: NixOS installs Flux at boot

Every node of a new cluster SHALL run NixOS with k3s, and Flux SHALL be installed by the Flux Operator, which k3s lays in from files that NixOS put on the server, without a command from a person.
Those files SHALL hold only the Flux Operator, its `FluxInstance` with what guards it against deletion, one `GitRepository`, its first `Kustomization`, and what must be there before the branch is applied: a network that is not k3s's own with the definitions it looks for, the decryption key, and the public keys for commits.

**Reason**: what is set up by hand at the start has to be maintained by hand afterwards.
**Relies on**: world assumption A743.

#### Scenario: A server boots for the first time

- **WHEN** the server of a new cluster boots and can reach its Git server
- **THEN** Flux applies the newest commit of the cluster branch without anyone running a command

#### Scenario: A program is added to the server's files

- **WHEN** a change adds an object to the server's files that the requirement does not name
- **THEN** the change is refused in review and the object goes into the cluster branch

### Requirement: Everything else comes from the cluster branch

Flux SHALL follow one branch through a `GitRepository` and `Kustomization` objects, and SHALL remove from the cluster what is removed from the branch.
No other source of cluster objects SHALL be used on a new cluster.

#### Scenario: A file is removed from the branch

- **WHEN** a commit removes a program's file from the cluster branch
- **THEN** Flux removes the program from the cluster

### Requirement: Each cluster has one directory inside modules

Everything that describes one new cluster SHALL lie in `modules/clusters/<name>/`: `default.nix` names its parts, `nodes.nix` its machines, `git.nix` what goes to its cluster branch, and `tests/` holds its runtime tests.
A part that more than one cluster can use SHALL be a deferred module in `modules/kubernetes/`, with its Chainsaw tests in `modules/kubernetes/tests/<part>/`.

**Scope**: the cluster's encrypted secrets stay in `secrets/clusters/<name>/`. The tree `kubernetes/` outside `modules/` was a stopgap for the k3d experiment and stays until that goes.
**Commentary**: every file in `modules/` is loaded as a flake-parts module unless its path holds a name that begins with an underscore. A deferred module is carried by such a file as a value and evaluated only for the clusters that name it.

#### Scenario: A cluster is added

- **WHEN** a change adds a new cluster
- **THEN** its description is a new directory in `modules/clusters/`, and nothing new is added to `kubernetes/`

### Requirement: Files that name our store paths are not committed on main

A rendered file that names a store path of a program of ours SHALL be the output of a build and SHALL NOT be committed on `main`.

**Reason**: a store path changes with every update of nixpkgs, so each update would also have to rewrite those files.
**Scope**: how the files reach the branch that Flux follows is open (design, Open Questions). nixkube's generated manifest names nixkube's own store paths and stays committed.

#### Scenario: A rendered file is added to main

- **WHEN** a pull request to `main` adds a rendered cluster file that names a store path of ours
- **THEN** review refuses it

### Requirement: A real cluster accepts signed commits only

Before a real cluster runs, its `GitRepository` SHALL set `spec.verify` with `mode: HEAD` and a Secret that holds only the public keys the repository owner has named.

**Reason**: whoever can push to the branch can change the cluster.
**Relies on**: world assumption A742. The newest commit alone is verified, so its signer answers for the commits below it.
**Evidence**: none yet. The runtime test uses unsigned commits over plain http.

#### Scenario: An unsigned commit is pushed

- **WHEN** the newest commit of a real cluster's branch is not signed by a listed key
- **THEN** Flux reports `SourceVerified=False` and the cluster keeps what the last accepted commit described

#### Scenario: A real cluster is described without signatures

- **WHEN** a change describes a real cluster whose `GitRepository` has no `spec.verify`
- **THEN** a check fails before the change merges

### Requirement: Our programs run from fixed store paths

A program of ours SHALL reach its container through nixkube's CSI driver by a fixed store path that the cluster branch names.
Nothing SHALL be built or evaluated in the cluster, and we SHALL build no container image.

**Reason**: the commit then fixes what runs, and there is no image of ours to maintain.
**Commentary**: the fallback is nix-snapshotter, a containerd plugin that k3s already contains. It also runs programs from the Nix store, but needs an image description for each program. It is used only if nixkube fails us.

#### Scenario: A pod asks for a build

- **WHEN** a file in the cluster branch names a program by `flakeRef` or `nixExpr`
- **THEN** a check fails before the change merges

### Requirement: Ready-made images are fetched by Nix by digest

Each ready-made image that a new cluster uses SHALL be fetched by Nix by its digest and placed on every node before the pods that use it start.

#### Scenario: An image's tag moves

- **WHEN** a publisher points an image's tag at other content
- **THEN** the nodes keep the content whose digest Nix fetched

### Requirement: A program is in the cache before the commit that names it

Before a commit that names a fixed store path reaches the cluster branch of a real cluster, the program SHALL be built, its closure uploaded to the fleet's binary cache and pinned there, and the cache asked for every path of that closure.
A failure of any of these steps SHALL keep the commit off the branch.
The pin SHALL stay as long as the branch names the path.

**Reason**: a node downloads the program from the cache, and an update whose program is missing fails.
**Relies on**: world assumption A744.

#### Scenario: An upload fails

- **WHEN** a program is built and its upload to the cache fails
- **THEN** the commit that names it does not reach the cluster branch

#### Scenario: A pinned program is older than the cache's limit

- **WHEN** a program has been in the cache for longer than 30 days and the cluster branch still names it
- **THEN** a node that lacks it can download it

### Requirement: A program is replaced without losing requests

Each Deployment of ours SHALL have a readiness probe, SHALL set `maxUnavailable: 0`, and SHALL set `lifecycle.preStop.sleep` to five seconds.

**Reason**: Kubernetes ends the old copy and redirects its traffic at the same time, and the redirection finishes later. In ten moves between two nodes, 176 requests were lost without the wait and none with it.
**Relies on**: world assumption A741.
**Scope**: a planned replacement. A node that fails suddenly, a connection that stays open longer than the wait, and a program that allows only one copy at a time are not covered. The measurement used k3s's own network, not Cilium.

#### Scenario: A new version replaces the old one

- **WHEN** a commit names a new version of a program while clients ask it continuously with short requests
- **THEN** every request is answered, by the old version or by the new one

#### Scenario: A Deployment lacks the wait

- **WHEN** a Deployment of ours has no `preStop` wait, no readiness probe, or another `maxUnavailable`
- **THEN** a check fails before the change merges

### Requirement: Secrets are in the branch only in encrypted form

A Secret in the cluster branch SHALL be encrypted with sops to the cluster's age key and decrypted in the cluster by Flux, without a secrets operator.
The private age key SHALL be neither in the repository in plain text nor in a node's Nix store.

#### Scenario: A Secret changes

- **WHEN** a commit changes an encrypted Secret in the cluster branch
- **THEN** the cluster holds the new value, and the branch shows it only in encrypted form
