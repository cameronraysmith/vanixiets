## MODIFIED Requirements

### Requirement: One home-manager integration aspect per class

`flake.modules.{nixos,darwin}.home-manager-integration`, imported by every NixOS and darwin host, SHALL be the only writer of home-manager's integration settings, SHALL generate from the host's attachments the values the scenario "What the aspect generates" lists, and SHALL add no assertion of its own that an attached account exists, which could not fail (the last two scenarios). `custom.laptop.primaryUser` SHALL NOT exist; `laptop.nix` SHALL read the registry's `primaryUser`.

#### Scenario: What the aspect generates

- **WHEN** the aspect's definitions are read
- **THEN** it sets `home-manager.useGlobalPkgs`, `useUserPackages` and `backupFileExtension`, and `home-manager.sharedModules = [ flake.modules.homeManager.package-order ]` (every home's packages in one sorted order); one `home-manager.users.<account>` per attachment, of the form `{ imports = flake.users.<account>.modules ++ extraImports ++ [ overrides ]; _module.args.flake = flake.lib.homeFlake; }` on NixOS and `{ imports = flake.users.<account>.modules ++ map (n: flake.modules.homeManager.${n}) flake.darwinHomeParts ++ extraImports ++ [ overrides ]; _module.args.flake = flake.lib.homeFlake; }` on darwin, where `flake.darwinHomeParts` is a `listOf str` option this aspect's file declares, in that order; because a list option's equal-priority definitions merge by import depth as well as sibling order (A344), an `overrides` list whose order reaches a derivation carries an order priority, as stibnite's crs58 `home.packages` does with `lib.mkAfter`, which keeps it in its parent-revision order (task 4.7); on NixOS, `hm-sops-bridge.users` for the attachments with `sopsBridge`; on darwin, `system.primaryUser` from the `admin` attachment and `users.users.<account>.uid` from each `uid`

#### Scenario: The generated values equal the hand-written ones

- **WHEN** each host's `home-manager.users` names, `hm-sops-bridge.users` names, darwin `system.primaryUser` and darwin uids are read before and after
- **THEN** they are equal, and each attached home's `home.activationPackage.drvPath` equals its parent-revision value, except that every darwin attached home also imports the parts of `flake.darwinHomeParts`, as the `per-user-mac-preferences-interface` requirement `The darwin home parts are a declared list appended by the integration` states

#### Scenario: No host writes them by hand

- **WHEN** `rg -n 'hm-sops-bridge\.users\.[a-z]+ =|home-manager\.users\.[a-z0-9]+ =|system\.primaryUser =|custom\.laptop\.primaryUser|useGlobalPkgs' modules/machines modules/darwin/laptop.nix modules/clan/inventory/services/users` runs
- **THEN** it finds nothing

#### Scenario: An attachment for an account nothing creates

- **WHEN** a throwaway tree attaches a `flake.users` key with no clan user instance to a NixOS host
- **THEN** evaluating that host's configuration fails on NixOS's own user assertions, naming the account (`Exactly one of users.users.<a>.isSystemUser and users.users.<a>.isNormalUser must be set.` and `users.users.<a>.group is unset.`), and, for a user with a commit-signing key, on the commit-signing vars assertion naming the host; the aspect adds no assertion of its own, because home-manager's NixOS module defines `users.users.<a>` for every home, so a test that the attribute exists cannot fail

#### Scenario: A darwin attachment declares its account

- **WHEN** an account is attached to a darwin host
- **THEN** the integration aspect itself declares `users.users.<a>` with the attachment's recorded uid, so there is no unmatched case to detect
