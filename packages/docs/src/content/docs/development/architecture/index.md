---
title: Architecture
---

Architecture documentation for the vanixiets multi-machine infrastructure configuration.

This repository manages a heterogeneous fleet of darwin and NixOS machines, listed in `modules/lib/hosts.nix`, using declarative Nix configuration.
The infrastructure coordinates nix-darwin laptops (argentum, rosegold, stibnite; blackphos is a reserved name with no machine), NixOS cloud servers (cinnabar, electrum, galena, magnetite, scheelite) and a NixOS laptop (pyrite) through deferred module composition, clan multi-machine orchestration, and terranix cloud provisioning.

## Overview

The architecture follows a feature-based organizational pattern where capabilities are defined once and consumed by machine configurations.
Infrastructure provisioning, system deployment, and secrets management are separated into distinct layers with clear boundaries.

The system integrates four major architectural components.
Deferred module composition provides feature-based module organization with auto-discovery mechanisms that eliminate manual registration.
Clan orchestrates deployment across darwin and nixos machines through a unified command interface.
Terranix provisions cloud infrastructure on Hetzner and GCP with toggle mechanisms for cost control.
Five-layer overlay composition enables surgical package fixes without system-wide rollbacks when nixpkgs packages break.
Secrets management uses clan vars for all secrets with legacy sops-nix during migration, all using age encryption.

## System Specification

[Architecture](/development/architecture/architecture/) provides a system specification following AMDiRE methodology with component models, function models, behavior models, interface models, and data models.

## Architecture Decision Records

[ADRs](/development/architecture/adrs/) documents all major technical and design decisions with context, alternatives considered, and consequences.

## Reference Documentation

- [Handling Broken Packages](/guides/handling-broken-packages) - Operational guide for multi-channel nixpkgs stable fallbacks
