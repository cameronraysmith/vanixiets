---
title: Reference repositories
description: Upstream sources worth reading, by topic, and how their local copies are kept.
sidebar:
  order: 4
---

These are the upstream sources worth reading, by topic.
A local copy of one lies at `$(ghq root)/<host>/<owner>/<repo>`.
That root is `~/ghq`, except on magnetite, pyrite and stibnite, where the accounts of the host share one read-only tree, `/var/lib/ghq`.

- **Is there a copy?** `ghq list -p <name>` decides, because it reads the file system.
- **Get a missing one** with `ghq-sync <url>`, a program of this repository (`pkgs/by-name/ghq-sync/`). It makes a small clone, without history and old file contents, and tells your zoxide about it.
- **Read another revision** than the one checked out only after `ghq-sync --hydrate <rev> <path-or-owner/repo>`, which fetches the files that it needs.

The skill `dependency-source-acquisition` has the rest.

For clan orchestration, secrets, and networking:

- `clan/clan-core`: clan source
- `clan/clan-infra`: the primary production reference, flake-parts without import-tree
- `Qubasa/infra`, `Mic92/dotfiles`, `pinpox/nixos`: clan-core maintainers' own clan configurations
- `jfly/snow`, `Enzime/dotfiles-nix`, `onixcomputer/onix-core`: third-party clan usage

For the flake's module structure:

- `hercules-ci/flake-parts`: flake-parts source
- `vic/import-tree`: the auto-discovery mechanism
- `mightyiam/dendritic`: the original pattern description
- `vic/dendrix`, `drupol/infra`, `mightyiam/infra`, `GaetanLepage/nix-config`: reference implementations
- `molybdenumsoftware/nixpkgs.molybdenum.software`: a minimal dendritic plus clan combination
- `denful/den` and `sini/gen`: vocabulary and principles for aspects, entities, relations and policies; not adopted
- `https://gist.github.com/sini/23a94fc1265cc973ded1201c7326e7a9`: sini's analysis of how gen could restructure clan-core's inventory resolution and evaluation; upstream proposals, not adopted here
- `nix-community/nix-unit` and `cameronraysmith/nix-unit-flake-parts`: Nix unit testing

For the build, Kubernetes, and cloud-provisioning layers:

- `nix-community/buildbot-nix` and `Mic92/niks3`: the CI and binary-cache NixOS modules
- `arnarg/nixidy` and `arnarg/cluster`: ArgoCD rendered-manifest generation, with an example cluster configuration
- `Lillecarl/easykubenix` and `Lillecarl/hetzkube`: Cluster API on Hetzner, with an example
- `terranix/terranix`: the Terraform-from-Nix layer
- `syself/cluster-api-provider-hetzner`: the Cluster API infrastructure provider
- `hetznercloud/terraform-provider-hcloud`, `cloudflare/terraform-provider-cloudflare`, `carlpett/terraform-provider-sops`: Terraform providers in use
- `isindir/sops-secrets-operator`, `smallstep/helm-charts`: in-cluster secrets and PKI

## Domain modeling sources

The `preferences-domain-driven-architecture`, `preferences-event-driven-systems`, and `preferences-functional-programming-theory` skill packages synthesize three sources, and the skills' vocabulary is easier to follow with the attribution in hand:

- Scott Wlaschin, *Domain Modeling Made Functional* (2018). Practical type-driven patterns in F#: smart constructors, workflows as pipelines, making illegal states unrepresentable, railway-oriented programming
- Debasish Ghosh, *Functional and Reactive Domain Modeling* (2016). Algebraic foundations in Scala: signatures, algebras and interpreters, laws as specifications, the module algebra pattern
- Kevin Hoffman, *Real World Event Sourcing* (2024). Event sourcing depth in Rust: aggregate design, projections, process managers, operational concerns
