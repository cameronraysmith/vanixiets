# Credits

This infrastructure configuration builds on work from the Nix community.

## Primary frameworks

### Flake-parts

- **[flake-parts](https://flake.parts)** by Robert Hensing (@roberth) and Hercules CI (@hercules-ci) - The modular flake framework that enables defining and integrating deferred modules to configure multiple systems

### Import-tree

- **[import-tree](https://github.com/vic/import-tree)** by Victor Borja (@vic) - finds every module below a directory

### Deferred module composition pattern documentation

The "dendritic" pattern is a community convention for aspect-based module organization using flake-parts and import-tree.

- **[dendrix](https://vic.github.io/dendrix/Dendritic.html)** by Victor Borja (@vic) - Community ecosystem, documentation, and dendritic module "distribution"
- **[dendritic](https://github.com/mightyiam/dendritic)** by Shahar "Dawn" Or (@mightyiam) - "Awesome" dendritic flake-parts

### Clan

- **[clan](https://clan.lol/)** - Multi-machine coordination and deployment framework

### Stable fallbacks

- **[mirkolenz/nixos](https://github.com/mirkolenz/nixos)** by Mirko Lenz - Multi-channel nixpkgs patterns and overlay composition strategies

## Reference implementations

These implementations informed the architectural patterns:

### Deferred module composition pattern examples

- **[drupol/infra](https://github.com/drupol/infra)** by Pol Dellaiera (@drupol) - Uses flake-parts based deferred modules and illustrates the "aspect"-based factorization of dependencies
- **[GaetanLepage/nix-config](https://github.com/GaetanLepage/nix-config)** by Gaétan Lepage (@GaetanLepage) - Uses flake-parts based deferred modules and illustrates configuration of a host possessing a GPU

### Clan references

- **[clan-infra](https://git.clan.lol/clan/clan-infra)** - Production clan usage by clan team
- **[qubasa/nixos-configs](https://git.clan.lol/Qubasa/nixos-configs)** - Clan core developer reference
- **[mic92/dotfiles](https://github.com/Mic92/dotfiles)** - Clan core developer reference

### Other inspirations

- **[NickCao/flakes](https://github.com/NickCao/flakes)** - Advanced flake techniques
- **[Misterio77/nix-config](https://github.com/Misterio77/nix-config)** - Reference nix-config

### Further sources

- [clan-core](https://git.clan.lol/clan/clan-core), and the configurations of [pinpox](https://github.com/pinpox/nixos), [jfly](https://github.com/jfly/snow), [Enzime](https://github.com/Enzime/dotfiles-nix) and [onixcomputer](https://github.com/onixcomputer/onix-core), which use clan too
- [nix-unit](https://github.com/nix-community/nix-unit), with which the structure of the configuration is tested
- [buildbot-nix](https://github.com/nix-community/buildbot-nix), the build service, and [niks3](https://github.com/Mic92/niks3), the binary cache
- [nixidy](https://github.com/arnarg/nixidy), [easykubenix](https://github.com/Lillecarl/easykubenix) and [hetzkube](https://github.com/Lillecarl/hetzkube), for Kubernetes described with Nix

Three books shaped the vocabulary of our skills for domain modeling and event sourcing:

- Scott Wlaschin, *Domain Modeling Made Functional* (2018)
- Debasish Ghosh, *Functional and Reactive Domain Modeling* (2016)
- Kevin Hoffman, *Real World Event Sourcing* (2024)

## Core technologies

- **[Nix](https://nixos.org/)** - Reproducible builds and deployments
- **[NixOS](https://nixos.org/)** - Linux distribution built on Nix
- **[nix-darwin](https://github.com/LnL7/nix-darwin)** - Nix-based macOS system configuration
- **[home-manager](https://github.com/nix-community/home-manager)** - User environment management with Nix
- **[sops-nix](https://github.com/Mic92/sops-nix)** - Secrets management for Nix
- **[terranix](https://terranix.org/)** - NixOS-native Terraform configuration

## Logo and fonts

- The snowflake in the logo of vanixiets is adapted from the "NixOS Logo" by [Simon Frankau](https://github.com/simon-frankau), [Tim Cuthbertson](https://github.com/timbertson) and [Daniel Baker](https://github.com/djacu) (maintained by the [NixOS Marketing Team](https://nixos.org/community/teams/marketing/)), from [nixos/branding](https://github.com/NixOS/branding), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Changes: it has one flat blue in place of its colors, is smaller, and is part of a larger drawing. vanixiets is not affiliated with the NixOS project.
- The typeface of these pages is [New Computer Modern](https://ctan.org/pkg/newcomputermodern) by Antonis Tsolomitis, under the GUST Font License.
- The icons in the slides are from [Lucide](https://lucide.dev), under the ISC license, and for those from Feather the MIT license.

The repository's [THIRD-PARTY.md](https://github.com/sciexp/vanixiets/blob/main/THIRD-PARTY.md) names the files that come from other projects, with their licenses.
