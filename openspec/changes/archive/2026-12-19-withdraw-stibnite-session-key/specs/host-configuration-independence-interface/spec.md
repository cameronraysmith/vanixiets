## MODIFIED Requirements

### Requirement: No host configuration reads another host's evaluated configuration

No module imported by a `nixosConfigurations.<h>` or `darwinConfigurations.<h>` configuration SHALL read `nixosConfigurations`, `darwinConfigurations` or a `flake` module argument's configurations. In particular, `flake.modules.{nixos,darwin}.ssh-known-hosts` SHALL take no `flake` module argument.

**Trust boundary**: this constrains the modules a host imports. Checks under `checks.<system>` and tests under `vmTests.<system>` may still read host configurations, and do so as drift oracles.

**Discharged by**: a source search of the modules every host imports for `nixosConfigurations.`, `darwinConfigurations.` and a `flake` module argument, run at the change's tip. Expected hits are confined to `modules/checks/`, `modules/vm-tests/` and to comments.

#### Scenario: The source search at the change's tip

- **WHEN** the `.nix` files under `modules/system`, `modules/nixos`, `modules/darwin`, `modules/home`, `modules/clan` and `modules/machines` are searched for those names
- **THEN** no non-comment hit is found

#### Scenario: Mutant restoring one cross-host read

- **WHEN** a throwaway tree adds to `stibnite/default.nix` a read of `inputs.self.nixosConfigurations.magnetite`
- **THEN** the source search reports that line
