## ADDED Requirements

### Requirement: The runtime test starts a cluster from Git

There SHALL be a runtime test, `vmTests.x86_64-linux.cluster-from-git`, that boots one server and at least two agents with NixOS and k3s, in which Flux is the first thing in the cluster, comes from the server's own files, and applies the first commit of a branch served inside the test.
The test SHALL apply no cluster object by a command of its own; what it changes, it changes by a commit.
The network of the cluster and the Secret with the decryption key are laid in by the server beside Flux.

#### Scenario: The cluster starts

- **WHEN** the machines boot and the branch holds its first commit
- **THEN** Flux reports the first commit as applied and every node is `Ready`

### Requirement: One set of files states what a healthy cluster is

The health of a new cluster SHALL be stated in Chainsaw files that only read the cluster, one for each of its parts, and the same files SHALL run against the virtual cluster of the runtime tests and against every real cluster that has the part.
A runtime test SHALL run them once its cluster has started.

**Commentary**: the files lie with the parts, in `modules/kubernetes/tests/<part>/`, because clusters share them. `chainsaw test` over that directory runs them against the cluster of the current kubeconfig.

#### Scenario: A part is unhealthy

- **WHEN** a part of the virtual cluster does not reach the state its file asserts
- **THEN** Chainsaw fails, names the object, and the runtime test fails

#### Scenario: The files run against a real cluster

- **WHEN** the files run against a real cluster
- **THEN** they create, change and delete nothing there, not even a namespace

### Requirement: Every Chainsaw file names its namespace

Every Chainsaw test of a new cluster SHALL name a namespace that the cluster already has.

**Reason**: Chainsaw creates a namespace for a test that names none, and a real cluster must not be written to.

#### Scenario: A test names no namespace

- **WHEN** a Chainsaw test of a new cluster names no namespace
- **THEN** review refuses it

### Requirement: A runtime test demands the number of Chainsaw tests that passed

A runtime test that runs Chainsaw files SHALL state how many tests must pass and SHALL fail when Chainsaw reports another number.

**Reason**: Chainsaw also succeeds when it finds no test.

#### Scenario: A directory of tests is empty

- **WHEN** Chainsaw finds fewer tests than the runtime test names, and all it finds pass
- **THEN** the runtime test fails

### Requirement: The script keeps what changes the cluster

A runtime test's own script SHALL hold only the steps that change the cluster, the waiting for them, and the watching of what follows, and SHALL NOT repeat what a Chainsaw file asserts.

**Reason**: a real cluster must not be changed to find out whether it is healthy.

#### Scenario: A state is asserted twice

- **WHEN** a script asserts a state at rest that a Chainsaw file already asserts
- **THEN** review removes it from the script

### Requirement: The runtime test needs no internet

Every image, program and chart that the runtime test uses SHALL be an input of its build, each ready-made image fetched by digest, and the Git server and the Nix cache SHALL run inside the test.

**Relies on**: world assumption A13.

#### Scenario: An image is missing

- **WHEN** a pod of the test names an image that was not given to its node
- **THEN** the pod does not start and the test fails

### Requirement: The two versions come from our own nixpkgs

The old and the new version that the test runs SHALL both be built from the flake's own nixpkgs, and the old one SHALL be marked so that its answer differs from the new one's.

#### Scenario: The program is asked for its version

- **WHEN** the test asks the program which version it is
- **THEN** the answer tells whether the old or the new store path runs

### Requirement: The runtime test shows a program arriving from the cache

The test SHALL run a program from a fixed store path, through nixkube installed by Flux, on an agent that did not hold that path, and SHALL assert before the first use that no agent holds it.

#### Scenario: The program runs on an agent

- **WHEN** Flux has applied the commit that names the program
- **THEN** the program answers from an agent, which now holds the path in nixkube's store

#### Scenario: An agent already holds the program

- **WHEN** an agent holds the path before the commit that names it is applied
- **THEN** the test fails, because it would no longer show a download

### Requirement: The runtime test shows an update by commit

A commit that names a new version SHALL, without any other command, lead to the new version answering from a machine other than the one that ran the old version.

#### Scenario: A new version is committed

- **WHEN** a commit names the new version
- **THEN** the program answers with the new version from another agent, and Flux reports the commit as applied

### Requirement: The runtime test shows that a missing path does no harm

A commit that names a store path the cache does not have SHALL leave the old version answering, and the test SHALL assert that Flux reports the commit as failed.

#### Scenario: A missing path is committed

- **WHEN** a commit names a path that no cache holds
- **THEN** nixkube reports the missing path, Flux reports the failure, and the old version still answers

### Requirement: The runtime test shows a decrypted Secret

The test SHALL make an age key while it runs, commit a Secret encrypted with sops to that key, and assert that a pod reads the decrypted value and that the branch does not hold it in plain text.
The test SHALL NOT use a key from the repository, neither for the Secret nor for the cache's signatures.

#### Scenario: An encrypted Secret is committed

- **WHEN** Flux applies a commit that holds the encrypted Secret
- **THEN** a pod reads the plain value, and a search of the branch's files does not find it

### Requirement: The runtime test shows a network policy changed by commit

A second runtime test, `vmTests.x86_64-linux.cluster-from-git-cilium`, SHALL start the same cluster with Cilium as its network and show that a policy refuses a pod's connection to the program, and that after a commit the same pod's connection is accepted.
A second pod that the policy allows throughout SHALL be answered while the first is refused.

**Reason**: one script for all steps would risk the limit of its size class. The second test does not repeat the steps of the first.

#### Scenario: A pod is refused and then allowed

- **WHEN** the policy refuses the first pod, and a commit then allows it
- **THEN** the first pod's requests fail before the commit and are answered after it, and the second pod's requests are answered throughout

### Requirement: The runtime test shows an open event stream surviving a replacement

A third runtime test, `vmTests.x86_64-linux.cluster-from-git-stream`, SHALL start the same cluster with Cilium and keep server-sent-events connections open while a commit replaces the program that serves them.
It SHALL assert that a client that names the last event it saw when it connects again receives every event exactly once and in order, and that a client that does not name it misses at least one.

**Reason**: the second client shows that events did happen while no connection was open, so the first client's complete list proves something.
**Commentary**: the server must be able to send again what a client missed. In the test it reads an event log that outlives its pods. That log has one writer, is never pruned and never goes away; the clients are the test's own program, not a browser; and both revisions are the same program under another number.

#### Scenario: The serving pod is replaced

- **WHEN** a commit replaces the program while a client holds an event stream open
- **THEN** the client that names its last event reconnects to the new copy and no event is missing from what it received

#### Scenario: A client does not name its last event

- **WHEN** a client reconnects without naming the last event it saw
- **THEN** the test finds events missing from what that client received

### Requirement: The equivalent of the whole k3d cluster runs from Git

A runtime test, `vmTests.x86_64-linux.cluster-local`, SHALL start the cluster of `modules/clusters/local/`, the equivalent of the whole k3d cluster with Flux in ArgoCD's place, and take everything after its network and Flux from a Git branch.
The assertions of the k3d cluster's Chainsaw files SHALL pass there, and a machine that is no node SHALL get a page of a program over HTTPS, checked against the root certificate.

**Commentary**: of the nine old assertion files, four are unchanged (cert-manager, step-ca, the issuer, the Gateway) and two have new names (the certificates and the route, which lead to GreptimeDB instead of ArgoCD). Three are replaced: ArgoCD's by one for Flux, the secrets operator's by one for the decrypted Secrets, and Cilium's by one that asks for every node.
**Evidence**: a run on pyrite on 24 December 2026, 511 s of script with 5.0 GB of guests; 11 Chainsaw tests passed. The certificate authority was made by the test.

#### Scenario: The cluster is healthy

- **WHEN** Flux has applied every unit of the branch
- **THEN** the Chainsaw tests of every part pass, 11 in number

#### Scenario: A machine outside asks for the page

- **WHEN** a machine that is no node asks for the page with the root certificate, and then without it
- **THEN** the first request is answered over HTTPS, and the second is refused for the unknown certificate

### Requirement: The Gateway API's definitions come before Cilium's operator

In a cluster with a Gateway run by Cilium, the server's files SHALL bring the Gateway API's definitions before Cilium, and the runtime test SHALL assert that they existed before the operator started and that the operator did not restart.

**Reason**: the operator looks for the definitions once, when it starts, and runs no Gateway without them.

#### Scenario: The definitions come late

- **WHEN** the definitions are created after the operator has started
- **THEN** the runtime test fails

### Requirement: Certificates and a Gateway address need no internet

A runtime test SHALL show that certificates from the cluster's own certificate authority are issued with the cluster's own DNS answering the names, and that a Gateway reaches `Programmed=True` with an address from k3s's own load balancer.

**Relies on**: world assumption A15.
**Commentary**: this is part of `vmTests.x86_64-linux.cluster-local`. The issuer checks step-ca's own certificate against the root. A cluster that takes its addresses from Cilium instead is not shown.

#### Scenario: Certificates and an address are assigned

- **WHEN** the certificate authority and the names are in the cluster branch
- **THEN** every `Certificate` reports `Ready=True` and the Gateway reports `Programmed=True`

#### Scenario: Nothing gives the Gateway an address

- **WHEN** k3s's load balancer is switched off and nothing takes its place
- **THEN** the Gateway reports `AddressNotAssigned` and the test fails

### Requirement: What the runtime tests do not show is stated beside them

Their description SHALL name what they do not show, and they SHALL NOT be cited as evidence for it:
- signed commits, or encrypted Git connections;
- a file removed from the branch, or a changed Secret;
- under Cilium, the move to a new version;
- a browser on an event stream, or a pruned event log;
- a machine's restart or failure, or a certificate's renewal;
- the fleet's cache, or lasting storage.

It SHALL say that no real cluster, cache or key was involved.

#### Scenario: The tests are cited for signatures

- **WHEN** a change cites a passing run as evidence that a cluster refuses unsigned commits
- **THEN** review refuses the change
