---
title: Kubernetes + Nix documentation
---

# Kubernetes + Nix documentation

This documentation suite covers the vanixiets Kubernetes + Nix development platform.
It provides reference architecture, component configurations, and workflow guides for local development through production deployment.

Target audience: developers working with vanixiets infrastructure who need to understand, configure, or deploy the Kubernetes stack.

## Quick start

For local development:
1. [Environment setup](workflows/01-environment-setup.md) - Install and configure local tools
2. [Local development](workflows/02-local-development.md) - Start k3s via k3d on OrbStack

For production deployment:
1. [ClusterAPI bootstrap](workflows/03-clusterapi-bootstrap.md) - Prepare management cluster
2. [Hetzner deployment](workflows/04-hetzner-deployment.md) - Deploy to Hetzner Cloud

## Documentation map

| Document | Path | Description |
|----------|------|-------------|
| Reference architecture | [architecture/reference-architecture.md](architecture/reference-architecture.md) | Comprehensive system architecture with diagrams and design principles |
| NixOS k3s server | [components/nixos-k3s-server.md](components/nixos-k3s-server.md) | k3s NixOS module configuration |
| Cilium CNI | [components/cilium-cni.md](components/cilium-cni.md) | Cilium container networking setup |
| step-ca TLS | [components/step-ca-tls.md](components/step-ca-tls.md) | Local certificate authority for development |
| cert-manager | [components/cert-manager.md](components/cert-manager.md) | Certificate lifecycle automation |
| sops-secrets-operator | [components/sops-secrets-operator.md](components/sops-secrets-operator.md) | GitOps-native secret management |
| nix-csi | [components/nix-csi.md](components/nix-csi.md) | Container storage interface with Nix integration |
| Environment setup | [workflows/01-environment-setup.md](workflows/01-environment-setup.md) | Initial local environment configuration |
| Local development | [workflows/02-local-development.md](workflows/02-local-development.md) | Running k3s locally via k3d |
| ClusterAPI bootstrap | [workflows/03-clusterapi-bootstrap.md](workflows/03-clusterapi-bootstrap.md) | Management cluster preparation |
| Hetzner deployment | [workflows/04-hetzner-deployment.md](workflows/04-hetzner-deployment.md) | Production deployment to Hetzner |
| GitOps operations | [workflows/05-gitops-operations.md](workflows/05-gitops-operations.md) | Day-2 operations and maintenance |
| Testing | [workflows/06-testing.md](workflows/06-testing.md) | Chainsaw integration tests and CI workflow |
| Cryolite charter | [cryolite-charter.md](cryolite-charter.md) | Programme charter for the `cryolite` cluster: intent, WRSPM strata, designations, machines M1–M6 and levels L0–L3, acceptance criteria and regulators, stage plan, billing surface (proposed) |
| ADR-001 | [decisions/ADR-001-local-dev-architecture.md](decisions/ADR-001-local-dev-architecture.md) | Local development architecture decision |
| ADR-007 | [decisions/ADR-007-nixos-vm-tests-for-k3s.md](decisions/ADR-007-nixos-vm-tests-for-k3s.md) | NixOS VM tests for the k3s substrate and the sibling cluster `cryolite`; local prototypes frozen (proposed) |
| ADR-008 | [decisions/ADR-008-reconciler-and-artifact-transport.md](decisions/ADR-008-reconciler-and-artifact-transport.md) | Flux reconciler for `cryolite` (proposed); its OCI artifact transport and image producers are superseded, 24 December 2026, by a Git branch and programs from fixed store paths |
| ADR-009 | [decisions/ADR-009-capi-node-management-and-networking.md](decisions/ADR-009-capi-node-management-and-networking.md) | Cluster API node management, multi-cloud seam, image path, and networking (proposed) |
| ADR-010 | [decisions/ADR-010-identity-tiers-and-non-circular-bootstrap.md](decisions/ADR-010-identity-tiers-and-non-circular-bootstrap.md) | Identity tiers T0/T1/T2, bootstrap levels L0–L3, machines M1–M6 (proposed) |

## Architecture overview

The platform follows a four-layer architecture with production parity between local and remote environments.

```text
+------------------+     +------------------+
|  LOCAL (macOS)   |     |  PRODUCTION      |
+------------------+     +------------------+
| OrbStack + k3d   |     | Hetzner VMs      |
| k3s (arm64)      |     | NixOS + clan     |
| Cluster stack    |     | k3s / ClusterAPI |
+------------------+     | Cluster stack    |
           \             +------------------+
            \                   /
             \                 /
              v               v
        +------------------------+
        |   Shared Nix Modules   |
        +------------------------+
```

See [reference architecture](architecture/reference-architecture.md) for the complete system diagram and detailed layer descriptions.

## Component index

- [nixos-k3s-server.md](components/nixos-k3s-server.md) - k3s NixOS module with server and agent configurations
- [cilium-cni.md](components/cilium-cni.md) - Cilium CNI for eBPF-based networking and network policies
- [step-ca-tls.md](components/step-ca-tls.md) - Smallstep CA for local development TLS certificates
- [cert-manager.md](components/cert-manager.md) - Automated certificate issuance and renewal
- [sops-secrets-operator.md](components/sops-secrets-operator.md) - In-cluster SOPS decryption for Kubernetes secrets
- [nix-csi.md](components/nix-csi.md) - CSI driver with Nix store integration

## Workflow index

- [01-environment-setup.md](workflows/01-environment-setup.md) - Install k3d, ctlptl, OrbStack, and configure local environment
- [02-local-development.md](workflows/02-local-development.md) - Start k3d cluster for local Kubernetes development
- [03-clusterapi-bootstrap.md](workflows/03-clusterapi-bootstrap.md) - Initialize ClusterAPI management cluster
- [04-hetzner-deployment.md](workflows/04-hetzner-deployment.md) - Deploy workload clusters to Hetzner Cloud
- [05-gitops-operations.md](workflows/05-gitops-operations.md) - Ongoing cluster operations and maintenance procedures
- [06-testing.md](workflows/06-testing.md) - Chainsaw integration tests and CI workflow

## Decision records

- [ADR-001: Local development architecture](decisions/ADR-001-local-dev-architecture.md) - Original local development architecture (historical)
- [ADR-005: Local cluster architecture revision](decisions/ADR-005-local-cluster-architecture-revision.md) - k3d + ctlptl via OrbStack (current approach)
- [ADR-007: NixOS VM tests for k3s](decisions/ADR-007-nixos-vm-tests-for-k3s.md) - Proposed NixOS VM tests and pure checks for the k3s substrate and a new sibling cluster `cryolite`; `local` and `local-k3d` stay frozen
- [ADR-008: Reconciler and artifact transport](decisions/ADR-008-reconciler-and-artifact-transport.md) - Flux for `cryolite`; the digest-pinned OCI artifact is superseded, 24 December 2026, by a Git branch, whose commits are signed before the first real cluster; ArgoCD stays for `local-k3d`
- [ADR-009: CAPI node management and networking](decisions/ADR-009-capi-node-management-and-networking.md) - cluster-api-k3s + CAPH nodes, typed platform seam, per-role snapshots, deferred admin overlay; superseded in part, 24 December 2026: a configuration change is a commit and replaces no node
- [ADR-010: Identity tiers and non-circular bootstrap](decisions/ADR-010-identity-tiers-and-non-circular-bootstrap.md) - Stable cluster identity versus disposable node identity; L0–L3 bootstrap without a seed host

## Key commands quick reference

| Action | Command |
|--------|---------|
| Start local cluster | `just k3d-full` |
| Stop local cluster | `just k3d-down` |
| Check k3s status | `kubectl get nodes` |
| Deploy manifests | `kluctl deploy -t local` |
| View cluster info | `kubectl cluster-info` |
| Check all pods | `kubectl get pods -A` |
| Validate secrets | `kubectl get secrets -A` |

## Related resources

### Reference repositories

- [hetzkube](https://github.com/Lillecarl/hetzkube) - easykubenix Hetzner example
- [easykubenix](https://github.com/nixidae/easykubenix) - Nix-based Kubernetes manifests (exported from [nixidae](https://github.com/nixidae/nixidae))
- [nixidy](https://github.com/arnarg/nixidy) - ArgoCD rendered manifests pattern
- [kin](https://github.com/AodhanHayter/kin) - clan-managed k3s cluster pattern (below)

### Clan-managed k3s pattern

[kin](https://github.com/AodhanHayter/kin) runs a k3s cluster whose nodes are clan-managed NixOS machines.
Each node runs k3s from the NixOS k3s module in a server or agent role, the nodes join with a shared token generated as a clan var, and workloads are delivered as `services.k3s.manifests` entries, mostly `HelmChart` resources, which k3s applies from its manifests directory.
A hybrid that keeps clan and NixOS for the nodes and hands workloads to Flux is the natural extension; [ADR-008](decisions/ADR-008-reconciler-and-artifact-transport.md) D8.3 already places Flux's install manifests in the node closure through the same manifests directory.

### Project context

See [vanixiets CLAUDE.md](/CLAUDE.md) for complete project context including:
- Machine fleet details
- Related local repositories in `~/projects/nix-workspace/` and `~/projects/sciops-workspace/`
- Current task overview for IaC GitOps Kubernetes deployment
