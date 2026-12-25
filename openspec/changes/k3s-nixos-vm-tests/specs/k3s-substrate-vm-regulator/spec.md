## ADDED Requirements

### Requirement: The repository's k3s module is tested unchanged

Every test of the k3s module SHALL build its machines from `flake.modules.nixos.k3s-server` as the flake exposes it, adding only option values and settings that the module does not own, and SHALL NOT repeat the module's content.

#### Scenario: A test repeats the module

- **WHEN** a test of the module sets a k3s flag, kernel module, sysctl or firewall port that the module already declares
- **THEN** review refuses the test, because its success would say nothing about the module

### Requirement: The evaluated module is checked without a virtual machine

There SHALL be a check, `checks.x86_64-linux.k3s-server-eval`, that evaluates the module and compares with literals the k3s command line (`--flannel-backend=none`, `--disable-network-policy`, `--disable-kube-proxy`, `--disable-cloud-controller`, each `--disable=` entry, and the two address ranges of a server), the kernel modules, the sysctls and the firewall ports.
The check SHALL also fail when the module sets options of a containerd that is not enabled.

#### Scenario: A flag is removed

- **WHEN** `--disable-kube-proxy` is removed from the module
- **THEN** the check fails and names the flag

#### Scenario: A setting without effect is added

- **WHEN** the module sets `virtualisation.containerd.settings` while `virtualisation.containerd.enable` is false
- **THEN** the check fails and names the setting

### Requirement: The module fits the role and the network it configures

The module SHALL pass to an agent only options that the `k3s agent` command knows, and its firewall SHALL open the port of the tunnel protocol that our Cilium settings choose.
`checks.x86_64-linux.k3s-server-eval` SHALL evaluate both roles and fail when either does not hold.

#### Scenario: An agent gets a server's option

- **WHEN** the module with `role = "agent"` passes `--disable-kube-proxy` or another option that only `k3s server` knows
- **THEN** the check fails and names the option

#### Scenario: The tunnel's port is closed

- **WHEN** our Cilium settings choose Geneve and the module's firewall does not open UDP port 6081
- **THEN** the check fails and names the port

### Requirement: The module's k3s is observed on a booted machine

There SHALL be a runtime test that boots one machine with the module and no network plugin, and asserts that `k3s.service` is active, that the node's `Ready` condition is `False` with the reason `KubeletNotReady` and a message naming the missing network plugin, and that no flannel interface and no kube-proxy process exist.

#### Scenario: The node waits for a network plugin

- **WHEN** the machine has booted and `k3s.service` is active
- **THEN** the node is `NotReady` for the missing network plugin and for no other reason

### Requirement: The module's system settings are observed on a booted machine

The same runtime test SHALL assert on the running machine that the module's kernel modules are loaded, that its sysctls have their values, that TCP port 6443 is reachable and an unlisted port is not, and that a user without rights cannot read the kubeconfig.

#### Scenario: A port is removed from the firewall

- **WHEN** port 6443 is removed from the module's firewall list
- **THEN** the test fails at the assertion that the port is reachable

### Requirement: The tests' cluster token authorizes nothing outside the test

The token that the machines of a test share SHALL be a file of the test's own build or made while the test runs, and SHALL NOT come from the environment, a repository secret or a real cluster.

#### Scenario: A test needs a token

- **WHEN** a test starts a second node
- **THEN** the node joins with the test's own token, and that token opens no real cluster

### Requirement: Each test of the module is shown to fail

The change that adds a test of the module SHALL record at least two changes to the module that made the test fail, with the failure, and SHALL leave the module without them.

#### Scenario: A test lands without such a record

- **WHEN** a pull request adds a test of the module and records no failure
- **THEN** review refuses it until the record is there
