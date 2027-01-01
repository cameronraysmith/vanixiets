<div align="center">

# vanixiets

**/vɑn.ɪks.its/**: something from nothing

<a href="https://nix.dev/concepts/flakes" target="_blank">
  <img alt="Nix Flakes Ready" src="https://img.shields.io/static/v1?logo=nixos&logoColor=d8dee9&label=Nix%20Flakes&labelColor=5e81ac&message=infrastructure&color=d8dee9&style=for-the-badge">
</a>

[![nixbot][nixbot-badge]][nixbot-link] [![Docs][docs-badge]][docs-link] [![License][license-badge]][license-link]

**declarative, reproducible, type-safe infrastructure with nix flake modules**

> And all this to realize compositional algebras of graded effects discharged through capability interfaces and their handlers, converging asymptotically on the conjectural internal language of compositional software architecture, from heterogeneous components to support experimentation, discovery, and understanding of the past in the present for the future.

[Documentation][docs-link] • [Getting Started](https://infra.cameronraysmith.net/guides/getting-started) • [Architecture](https://infra.cameronraysmith.net/concepts/architecture-overview) • [Discussions](https://github.com/sciexp/vanixiets/discussions)

</div>

---

## Overview

Nix flake-based system configurations for NixOS, nix-darwin, and home-manager using deferred module composition and clan.

It also publishes an [apm](https://github.com/microsoft/apm) marketplace of agent-skill plugins that any project can install, independently of the Nix configurations.

## Quick Start

This is the configuration of our own computers, and no template.
Its secrets open only with our keys, and a machine installed from an unchanged copy lets us in.

- **To set up a Mac of our group,** follow [Getting started](https://infra.cameronraysmith.net/guides/getting-started/), which first says what changes on the computer.
- **For machines of your own with this structure,** read [Keys for your own fleet](https://infra.cameronraysmith.net/guides/keys-for-your-own-fleet/).
- **To look around,** enter the development shell. It activates no configuration:

  ```bash
  git clone https://github.com/sciexp/vanixiets.git
  cd vanixiets
  bash scripts/bootstrap.sh    # only without Nix; then open a new terminal here
  nix develop
  ```

`bash scripts/bootstrap.sh` says what it will change and asks before it does; a Nix that is already there stays as it is, and `--dry-run` installs nothing.
On a Mac, FileVault does not protect `/nix`, where Nix keeps everything, so keep nothing secret there.
The script also offers [direnv](https://direnv.net), with which the development shell is entered by itself; `make bootstrap` runs the same script with the yes to direnv already given, and it still asks its other questions.

## Features

⊕ **Deferred module composition** - import-tree auto-discovers Nix files organized by feature category (aspect) rather than host, where each file is a flake-parts module that assigns deferredModule values to class-organized namespaces (`flake.modules.darwin.*`, `flake.modules.homeManager.*`, `flake.modules.nixos.*`)

⋈ **Per-package nixpkgs channel selection** - Multi-channel overlay architecture enables unstable default with selective stable fallbacks via `modules/nixpkgs/overlays/stable-fallbacks.nix` without holding back rolling upgrades for the entire package set.

⊛ **Cross-platform deployment targets** - NixOS, nix-darwin, or home-manager configurations

⊎ **Multi-user configuration patterns** - Admin users with integrated system/home-manager configurations and non-admin users with system-integrated or standalone home-manager deployments

⊢ **Declarative secrets management** - sops-nix integration with age encryption for managing encrypted secrets and integration with clan vars.

⊠ **Composable package overlays** - layered overlay composition (multi-channel access → stable fallbacks → custom packages → build overrides → flake input overlays) for package customization and dependency management

↯ **Reproducible development environments** - Standard nix development shell(s) with direnv auto-activation and just task runner recipe for each CI job to support reproducible local
development testing

## Documentation

**Getting Started:**
[Setup Guide](https://infra.cameronraysmith.net/guides/getting-started) • [Host Onboarding](https://infra.cameronraysmith.net/guides/host-onboarding) • [Home Manager Onboarding](https://infra.cameronraysmith.net/guides/home-manager-onboarding)

**Architecture:**
[Architecture overview](https://infra.cameronraysmith.net/concepts/architecture-overview) • [Deferred module composition](https://infra.cameronraysmith.net/concepts/deferred-module-composition) • [System-user integration](https://infra.cameronraysmith.net/concepts/system-user-integration) • [Repository structure](https://infra.cameronraysmith.net/reference/repository-structure)

**Operations:**
[Secrets management](https://infra.cameronraysmith.net/guides/secrets-management) • [Handling broken packages](https://infra.cameronraysmith.net/guides/handling-broken-packages) • [Adding custom packages](https://infra.cameronraysmith.net/guides/adding-custom-packages)

**Agent skills:**
[Consuming marketplace plugins](https://infra.cameronraysmith.net/guides/consuming-marketplace-plugins)

**Working on this repository:**
[Working in a checkout](https://infra.cameronraysmith.net/about/contributing/working-in-a-checkout) • [How a change lands](https://infra.cameronraysmith.net/about/contributing/ci-cd-setup/#merging-a-pull-request) • [Module tree](modules/README.md) • [Checks](modules/checks/README.md) • [Homes](modules/home/README.md) • [Agent programs and skills](modules/home/ai/README.md) • [Specifications and changes](openspec/README.md)

**Reference:**
[CI jobs](https://infra.cameronraysmith.net/reference/ci-jobs) • [Justfile recipes](https://infra.cameronraysmith.net/reference/justfile-recipes) • [Flake apps](https://infra.cameronraysmith.net/reference/flake-apps)

📘 **Full documentation:** <https://infra.cameronraysmith.net/>

## License

[Apache-2.0](LICENSE). [THIRD-PARTY.md](THIRD-PARTY.md) names the files that come from other projects and that this license does not cover.

The license gives no right to use the names and logos of SciExp and its projects, such as the logos in `modules/brand`.

## Credits

Built with [flake-parts](https://github.com/hercules-ci/flake-parts), [import-tree](https://github.com/vic/import-tree), [clan-core](https://clan.lol), and overlay patterns from [mirkolenz/nixos](https://github.com/mirkolenz/nixos).

See [complete credits](https://infra.cameronraysmith.net/about/credits) for full acknowledgments.

<details>
<summary>Origin of the name</summary>

**vanixiets** is a contraction of *van niets iets* ("from nothing, something"), capturing the Nix philosophy that build environments start empty and all dependencies must be explicitly declared.

The name pays homage to Eelco Dolstra's etymology for Nix itself:

> "The name Nix is derived from the Dutch word *niks*, meaning nothing; build actions do not see anything that has not been explicitly declared as an input."
>
> — Dolstra, de Jonge & Visser (2004)[^1]

</details>

[nixbot-badge]: https://nixbot.scientistexperience.net/badge/0a739af5-1328-49f1-bdaf-655a79191ec5.svg
[nixbot-link]: https://nixbot.scientistexperience.net/repos/github/sciexp/vanixiets
[docs-badge]: https://img.shields.io/badge/docs-infra.cameronraysmith.net-blue
[docs-link]: https://infra.cameronraysmith.net
[license-badge]: https://img.shields.io/badge/license-Apache--2.0-blue
[license-link]: https://spdx.org/licenses/Apache-2.0.html

[^1]: Dolstra E, de Jonge M, Visser E. Nix: A Safe and Policy-Free System for Software Deployment. *LISA '04: 18th USENIX Large Installation System Administration Conference*. 2004;79–92. <https://www.usenix.org/conference/lisa-04/nix-safe-and-policy-free-system-software-deployment>
