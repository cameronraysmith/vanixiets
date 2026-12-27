---
description: vanixiets repository overview, covering where detail lives, what the repository manages, and its layout.
---

## Repository overview

Before working in a directory, read its nearest `README.md`; detail this file leaves out lives there.
See `modules/README.md` for the module tree, evaluators and their measurements, lock bumps, runtime and darwin clone tests, size classes and remote builders; `modules/checks/README.md` for check definitions; `modules/home/ai/README.md` and `modules/home/ai/plugins/README.md` for agent harnesses, skills and the composition of this file; `pkgs/by-name/vanixiets-publish/README.md` for publishing.

vanixiets manages nix-darwin workstations, a bare-metal NixOS laptop, and NixOS cloud servers with [clan](https://clan.lol).
The flake is a flake-parts and import-tree flake in the dendritic pattern ([mightyiam/dendritic](https://github.com/mightyiam/dendritic)), so every module under `modules/` is discovered from the filesystem rather than listed in an explicit import set; adding a file is how a module is registered.

## Repository layout

`modules/` holds the flake-parts modules import-tree discovers, subdivided by concern: `clan/` for inventory and clan services, `darwin/` and `nixos/` for per-platform system configuration, `home/` for home-manager, `terranix/` for cloud resource declarations, `checks/` for flake checks, and `containers/`, `kubernetes.nix`, and `nixidy.nix` for the container and Kubernetes layers.
Every first-party derivation is a package in `pkgs/by-name/`, several of which override versions supplied by flake inputs; modules define the apps, checks and configuration that consume packages and never a derivation of their own (`modules/README.md`, "Where an addition goes").
`scripts/`, `secrets/`, `sops/`, `vars/`, and `terraform/` hold operational scripts, encrypted material, and generated Terraform state respectively; shared Nix helpers live in `modules/lib/`, never in a folder beside `modules/`.

`openspec/` holds change proposals and their specs; `openspec/changes/archive/` is deliberately tracked, which is why the `archive/` ignore rule in `.gitignore` is anchored to the repository root.
