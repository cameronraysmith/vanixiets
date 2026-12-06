## ADDED Requirements

### Requirement: One action starts or resumes a burst node

A person SHALL start a new burst node, or resume a stopped one, with one action on the person's machine, and SHALL then attach to it through a portal without preparing anything on it by hand.

**Discharged by**: `burst-compute-node-interface` requirements `The create command carries the policy's limits on every platform call` and `A portal reads only the policy and the node's name`.
**Relies on**: A640 or A641, and A642.

#### Scenario: A person needs capacity

- **WHEN** a person asks for a burst node
- **THEN** one action produces a burst node they can attach to, and no further step on the node is theirs to take

#### Scenario: A stopped node is wanted again

- **WHEN** a person resumes a stopped burst node
- **THEN** the same one action makes it attachable again

### Requirement: The node profile is present before attach

The node profile SHALL be present on a burst node before the node is offered for attach, realised in its store before the node starts rather than installed after it, and SHALL be one the fleet built and published.

**Discharged by**: `burst-compute-node-interface` requirements `The node profile is a published home configuration on the sandbox seam`, `Every start runs the sandbox setup for the node profile` and `Create refuses a node whose profile is not published`.
**Relies on**: A641 or A649, A645, A656.

#### Scenario: First attach

- **WHEN** a person first attaches to a burst node
- **THEN** the tools and context of the node profile are already there, and none of them was built on the node

#### Scenario: The fleet has not published the profile

- **WHEN** no published node profile is available
- **THEN** no burst node is offered for attach with a partial environment

### Requirement: Attaching verifies the node's identity

A person's attachment SHALL proceed only to a burst node whose host identity matches the one established when that node was created or last resumed, and SHALL refuse an identity it does not already trust instead of accepting it on first contact.

**Discharged by**: `burst-compute-node-interface` requirements `The client block forbids forwarding and pins its own known hosts` and, by the mode chosen, `In certificate mode, create and resume sign the node's host key` or `In pinned mode, the known-hosts file pins the platform endpoint's key`.
**Relies on**: A640, A651.
**Trust boundary**: the platform stands between the person's machine and the node in both modes, so this requirement does not hold against the platform itself.

#### Scenario: A node presents an unknown identity

- **WHEN** the machine answering a burst node's name presents a host identity not established at its creation or resume
- **THEN** the attachment stops before any session opens

#### Scenario: First attach to a new node

- **WHEN** a person attaches to a node created a moment earlier
- **THEN** its identity is already trusted from its creation, and no prompt asks the person to accept it

### Requirement: Node credentials exist only in memory for the node's running life

Every node credential on a burst node SHALL exist on it only in memory, for its running life, and SHALL NOT be present in its clean image, on its disk, or on any volume attached to it.

**Discharged by**: `burst-compute-node-interface` requirements `Node credentials reach only tmpfs` and `The model login is read from the decrypted file`.
**Relies on**: A642, A647.

#### Scenario: A node stops and resumes

- **WHEN** a burst node stops and its disk is later resumed
- **THEN** the resumed disk holds no node credential, and the credentials arrive again at start

#### Scenario: An image or volume is inspected

- **WHEN** a clean image or an attached volume is read
- **THEN** no node credential is found in it

### Requirement: A burst node holds only node credentials

A burst node SHALL hold no secret that a fleet host or a person's machine uses, only node credentials, and everything it holds SHALL count as readable by every agent that runs on it and by the platform.

**Discharged by**: `burst-compute-node-interface` requirements `In the sops route, the node secret file has one reader of its own` and `Node credentials are entered in the rotation registry`.
**Relies on**: A651; and A393 and A394 of the secret-rotation assumptions.

#### Scenario: A credential is proposed for nodes

- **WHEN** a credential a fleet host or a person's machine also uses is proposed for burst nodes
- **THEN** it is refused, and a credential issued for burst nodes alone is used instead

#### Scenario: A node is compromised

- **WHEN** an agent on a burst node reads everything the node holds
- **THEN** it gains only node credentials, each of which can be revoked without touching the fleet

### Requirement: A burst node starts without the person's machine

A burst node SHALL receive its node credentials and refresh its node profile at start without the person's machine taking part, so that a portal other than the person's can start it.

**Discharged by**: `burst-compute-node-interface` requirements `Node credentials reach only tmpfs` and `A start hook on the node runs setup and the secret install`.
**Relies on**: A642, A647, A658.
**Scope**: on an instance, which documents no start hook (A658), this requirement is undischarged: the create command's fallback runs the same steps but needs the person's machine.

#### Scenario: The person's machine is away

- **WHEN** a burst node starts while the person's machine is asleep or offline
- **THEN** the node still receives its node credentials and runs the node profile

### Requirement: The platform bounds a burst node's life

A burst node SHALL stop by the platform's action at its lifetime limit and after its idle period, whether or not a person is attached and whether or not anyone remembers it.

**Discharged by**: `burst-compute-node-interface` requirement `The create command carries the policy's limits on every platform call`.
**Relies on**: A640 or A643, and A644.

#### Scenario: A node is forgotten

- **WHEN** a person leaves a burst node running and does nothing more
- **THEN** the platform stops it no later than its lifetime limit

#### Scenario: A quiet attached session

- **WHEN** a person stays attached to a burst node with no activity
- **THEN** the node stops no later than its lifetime limit, even if the attach counts as activity

### Requirement: A burst node has no reach into the fleet

A burst node SHALL NOT be a member of the fleet mesh and SHALL reach no fleet service; only the person's machine opens a connection between them.

**Discharged by**: `burst-compute-node-interface` requirement `A node is in no mesh, registry or inventory`.
**Relies on**: A648.

#### Scenario: An agent on a node looks for the fleet

- **WHEN** an agent on a burst node tries to reach a fleet service
- **THEN** no route or credential the node holds reaches it

### Requirement: The person's panes on a node carry his interactive environment

Every new pane on a burst node SHALL open with the person's interactive environment from the node profile (his shell, prompt, tools and session variables), without the person preparing it by hand.

**Discharged by**: `burst-compute-node-interface` requirements `The node profile is a published home configuration on the sandbox seam` and `The node profile sets the sandbox platform facts for a node`.
**Relies on**: A659.
**Scope**: agents run inside these panes and inherit the same environment, so nothing here separates an agent's environment from the person's, and every node credential the profile installs is within an agent's reach.

#### Scenario: A new pane after attach

- **WHEN** a person attaches to a burst node and opens a new pane
- **THEN** the pane has the person's shell and tools, and an agent started in it has the same

### Requirement: Attaching lends the node nothing of the person's machine

Attaching to a burst node SHALL give the node no use of the person's keys or display, and no service of the person's machine beyond what the portal shows the person and what the person explicitly acts on.

**Discharged by**: `burst-compute-node-interface` requirement `The client block forbids forwarding and pins its own known hosts`.
**Relies on**: A650.

#### Scenario: An agent on a node wants to sign

- **WHEN** an agent on an attached burst node tries to use the person's keys
- **THEN** no key of the person's is reachable from the node

#### Scenario: A link appears in a pane

- **WHEN** a pane on the node shows a link
- **THEN** it opens on the person's machine only if the person clicks it

### Requirement: A burst node is rebuilt from the clean image when old or distrusted

A burst node whose disk is older than the rebuild period, or that ran a task the person marks untrusted, SHALL start afresh from the clean image instead of resuming, and every start SHALL refresh the node profile from the fleet's newest published one.

**Discharged by**: `burst-compute-node-interface` requirements `The create command carries the policy's limits on every platform call` and `A start hook on the node runs setup and the secret install`.
**Relies on**: A642, A658.

#### Scenario: An old disk

- **WHEN** a person resumes a burst node whose disk is older than the rebuild period
- **THEN** the node starts from the clean image instead

#### Scenario: An untrusted task

- **WHEN** a person marks a task a node ran as untrusted and asks for the node again
- **THEN** the node starts from the clean image instead of its disk

#### Scenario: A newer profile is published

- **WHEN** the fleet publishes a newer node profile and a node starts
- **THEN** the node runs the newer profile after its start

### Requirement: No store an agent could write is trusted by another node

No store that an agent-run burst node could have written SHALL be used as trusted by another burst node; a store shared among burst nodes SHALL come only from a step that runs no agent code and SHALL be checked against the fleet's signatures before use.

**Discharged by**: `burst-compute-node-interface` requirement `A shared store is written by a build step and verified before activation`.
**Relies on**: A645, A646, A656.

#### Scenario: A node exits cleanly with a volume attached

- **WHEN** an agent-run burst node exits cleanly with a shared store attached
- **THEN** what it wrote is not used by the next node

### Requirement: Every portal gets the same node

A burst node SHALL offer the same contract to every portal, and adding or replacing a portal SHALL change neither the node profile nor the limits a burst node runs under.

**Discharged by**: `burst-compute-node-interface` requirements `The policy is one literal every consumer reads` and `A portal reads only the policy and the node's name`.
**Relies on**: A650.

#### Scenario: A second portal is added

- **WHEN** a portal other than herdr starts burst nodes
- **THEN** its nodes run the same node profile under the same limits as the person's
