---
title: Contents
sidebar:
  order: 1
---

Task-oriented guides for common operations and workflows with this infrastructure.

## Orientation

- [Reading paths](/guides/reading-paths/) - Curated reading sequences through the documentation based on your goals

## Setup and Onboarding

- [Getting started](/guides/getting-started/) - Set up a new Mac, from the first tools to the first activation, with an example
- [Host onboarding](/guides/host-onboarding/) - Add a new darwin (macOS) or NixOS host with platform-specific workflows
- [User onboarding](/guides/home-manager-onboarding/) - Set up user environments with home-manager
- [Keys for your own fleet](/guides/keys-for-your-own-fleet/) - Give a copy of this repository its own keys and secrets

## Customization

- [Adding custom packages](/guides/adding-custom-packages/) - Create your own package derivations using the pkgs-by-name pattern

## Operations and Maintenance

- [Secrets management](/guides/secrets-management/) - Manage encrypted secrets with clan vars and legacy sops-nix
- [When something is down](/development/operations/when-something-is-down/) - First steps when a server, the private network, the alerts or sign-in fail
- [Releasing](/development/operations/releasing/) - Bring a merged change to the servers, or deploy by hand
- [Handling broken packages](/guides/handling-broken-packages/) - Fix broken packages from nixpkgs unstable with surgical stable fallbacks
- [MCP servers usage](/guides/mcp-server-usage/) - Configure and use Model Context Protocol servers
- [Consuming marketplace plugins](/guides/consuming-marketplace-plugins/) - Install this repository's agent-skill plugins in another project with the apm CLI

## Architecture References

For understanding the underlying patterns:
- [Deferred Module Composition](/concepts/deferred-module-composition) - Module organization pattern
- [Clan Integration](/concepts/clan-integration) - Multi-machine coordination and secrets
