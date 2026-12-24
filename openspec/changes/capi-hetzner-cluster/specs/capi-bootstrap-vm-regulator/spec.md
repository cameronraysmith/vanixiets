## ADDED Requirements

### Requirement: The production module has one bootstrap seam and the default leaves existing consumers unchanged

The production module `flake.modules.nixos.k3s-server` SHALL gain an option `k3s-server.bootstrap` with the values `clan-vars` (default) and `cloud-init`.
With the default, the module's evaluated configuration SHALL be identical to what it was before the option existed.
With `cloud-init`, the module SHALL enable `services.cloud-init` with the NoCloud datasource only, install the shim at `/opt/install.sh`, and order `k3s.service` after `cloud-final.service`.

**Evidence**: T1 integrity for ADR-009 D9.2, D9.3, D9.8, in `modules/nixos/k3s-server/capi-bootstrap.nix`; non-vacuity: the scenario below.

#### Scenario: The default changes an existing consumer

- **WHEN** the option is added and the evaluated configuration of a machine that imports the module is compared with its value before the option existed
- **THEN** the two are byte-identical, and any difference fails the S3.6 verification

### Requirement: The shim starts the image's own k3s

The shim SHALL ignore every `INSTALL_K3S_*` variable, SHALL link the closure's `k3s` binary where cluster-api-k3s expects it, and SHALL start `k3s.service` reading `services.k3s.configPath`.

#### Scenario: The provider asks for a download

- **WHEN** the shim runs with `INSTALL_K3S_*` variables that name another k3s version
- **THEN** nothing is downloaded and the image's own k3s starts

### Requirement: The bootstrap regulator boots the production image from a NoCloud seed shaped as the provider emits it

There SHALL be a runtime test, `vmTests.x86_64-linux.vm-k3s-capi-bootstrap`, that boots the `cryolite-server` image with `k3s-server.bootstrap = "cloud-init"` from a seed whose `user-data` is the rendered `KThreesControlPlane` bootstrap template and whose `runcmd` is cluster-api-k3s' own fixture text.
Every `contentFrom.secret` entry SHALL be resolved against secrets made for the test and never committed, and the test SHALL read no host environment, repository secret or network.

**Relies on**: world assumption A20.
**Evidence**: T2 adequacy for ADR-009 D9.9, R9.5 and ADR-010 R10.3; the fixture text is `INSTALL_K3S_SKIP_DOWNLOAD=true INSTALL_K3S_EXEC='server' sh /opt/install.sh`; non-vacuity: the mutations below.

#### Scenario: The seed carries no runcmd

- **WHEN** the `runcmd` is removed from the seed and the regulator is rebuilt
- **THEN** the regulator fails because `k3s.service` never becomes active

#### Scenario: A T0 item is inlined

- **WHEN** the token drop-in is rendered with inline `content` instead of `contentFrom.secret` and the regulator is rebuilt
- **THEN** the regulator fails at the assertion that every T0 file in the seed originated from a `contentFrom.secret` entry

### Requirement: The bootstrap test sees k3s start from the seed's configuration

The bootstrap test SHALL assert that `cloud-final.service` completed, that `k3s.service` is active with `ExecStart` reading `services.k3s.configPath`, and that the merged k3s configuration contains the token and CA paths from `/etc/rancher/k3s/config.yaml.d/`.

#### Scenario: The token drop-in is missing

- **WHEN** the token's file is removed from the seed
- **THEN** the test fails at the assertion on the merged configuration

### Requirement: T0 material lands where the design says and is not baked into the image

The bootstrap regulator SHALL assert that the Flux age-key `Secret` manifest is present under `/var/lib/rancher/k3s/server/manifests/` and applied to the cluster, that the etcd-S3 credential drop-in is present and referenced by the merged configuration, and that none of those files or their contents is present in the `cryolite-server` image closure before the seed is applied.

**Evidence**: T2 integrity for ADR-010 D10.4, R10.3; non-vacuity: the scenario below.

#### Scenario: The age key is baked into the image

- **WHEN** the test's age private key is added to `environment.etc` of `cryolite-server` and the regulator is rebuilt
- **THEN** the regulator fails at the closure assertion, and `checks.k8s-closure-secret-free-cryolite` of `k3s-nixos-vm-tests` fails independently

### Requirement: Node identity is fresh on every boot and the CA private key does not survive

The bootstrap regulator SHALL boot the same image from the same seed twice on fresh disks, SHALL assert that the two SSH host keys differ and that both carry certificates valid under the test's SSH CA, and SHALL assert that after `k3s.service` is active the SSH CA private key is absent from every filesystem of the guest, including cloud-init's instance data directory.

**Evidence**: T2 integrity for ADR-010 D10.1, R10.4, R10.e; non-vacuity: the mutations below.

#### Scenario: The host key is signed by a foreign CA

- **WHEN** the seed's SSH CA is replaced by a different test key and the regulator is rebuilt
- **THEN** the regulator fails at the certificate-validity assertion naming the CA fingerprint

#### Scenario: The CA key persists

- **WHEN** the deletion step is removed from the signing unit and the regulator is rebuilt
- **THEN** the regulator fails naming the path where the CA private key was found
