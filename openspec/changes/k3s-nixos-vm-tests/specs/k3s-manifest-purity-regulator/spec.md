## ADDED Requirements

### Requirement: A cluster's files are checked before they merge

There SHALL be a check over the files that Nix renders for a new cluster's branch that fails, naming the object, when an object contains a `flakeRef` or `nixExpr` field, names an image with the tag `latest` or without a tag, or names an image that is not among the images Nix fetches by digest for that cluster.
The check SHALL need no virtual machine.

#### Scenario: A pod would evaluate in the cluster

- **WHEN** a rendered object gains a `flakeRef` or `nixExpr` field
- **THEN** the check fails and names the object and the field

#### Scenario: An image was not fetched

- **WHEN** a rendered object names an image that the cluster's list of fetched images lacks
- **THEN** the check fails and names the object and the image

### Requirement: Deployments are checked for the safe replacement

The check SHALL fail, naming the object, when a Deployment of ours lacks a readiness probe, `maxUnavailable: 0` or `lifecycle.preStop.sleep` of five seconds.

#### Scenario: The wait is removed

- **WHEN** `lifecycle.preStop` is removed from a Deployment of ours
- **THEN** the check fails and names the Deployment

### Requirement: The files that install Flux are checked

There SHALL be a check that the Flux Operator installs exactly Flux's source, kustomize and notification controllers as Deployments from the server's files, that their images are the pinned ones and those that the operator's release names for that version of Flux, and that every source object is a `GitRepository`.
For a real cluster, the check SHALL also fail when the `GitRepository` lacks `spec.verify` with `mode: HEAD` and a `secretRef`.

#### Scenario: A further controller is added

- **WHEN** Flux's helm controller is added to the `FluxInstance` of the server's files
- **THEN** the check fails and names the Deployment

#### Scenario: A real cluster lacks the signature check

- **WHEN** the `GitRepository` of a real cluster has no `spec.verify`
- **THEN** the check fails and names the cluster

### Requirement: A cluster's description evaluates without building anything

Every package and check that renders a new cluster's files SHALL evaluate with `allow-import-from-derivation = false`.
A chart or an upstream YAML file SHALL be rendered in a build whose output is not read back during evaluation.

#### Scenario: A chart is read during evaluation

- **WHEN** a module of a new cluster reads the output of a derivation during evaluation
- **THEN** the evaluation fails and names the derivation

### Requirement: Evaluating a pull request needs only our own lock

Evaluating the checks and runtime tests of this change SHALL NOT evaluate a nixpkgs other than the flake's own or fetch a source that `flake.lock` does not hold.

#### Scenario: nixkube is rendered during evaluation

- **WHEN** a change makes a test of this change evaluate nixkube's own nixpkgs
- **THEN** review refuses it, and the committed manifest is used instead

### Requirement: nixkube's manifest is generated from one named commit

nixkube's manifest and the list of its images SHALL be committed files that name the one nixkube commit they come from, and one command SHALL regenerate both.
Where the runtime tests run, a check SHALL render the manifest again from that commit and fail when it differs from the committed one.

**Evidence**: none yet; the check does not exist, and adding it is an open task. Until then only a run of the command that changes neither file shows that they match.
**Scope**: a pull request will not run this check, so a green pull request is no evidence that the two still match.

#### Scenario: The manifest is edited by hand

- **WHEN** the committed manifest differs from what its nixkube commit renders
- **THEN** the check on the host that runs the runtime tests fails and shows the difference

### Requirement: No rendered file names a replaceable node

For a cluster whose nodes Cluster API creates and replaces, a check, `k8s-node-identity-free-<cluster>`, SHALL fail when a rendered file, the index of the cluster's secrets or the Clan inventory names such a node, its SSH host key or its Cilium WireGuard key.

**Reason**: a replaced node gets a new name and new keys, so nothing outside the cluster may depend on the old ones (ADR-010 D10.6).

#### Scenario: A secret is named after a node

- **WHEN** a secret of such a cluster is named after one of its nodes
- **THEN** the check fails and names the file

### Requirement: A node's Nix store holds no private key

A check, `k8s-closure-secret-free-<cluster>`, SHALL fail when the closure of a real cluster's node configuration contains a private key of that cluster or one of its encrypted secret files.
Public keys are allowed.

#### Scenario: A private key is baked in

- **WHEN** the private age key of a cluster is added to a file of a node's configuration
- **THEN** the check fails and names the store path that holds it
