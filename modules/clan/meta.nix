{ config, inputs, ... }:
{
  flake.clan = {
    meta.name = "test-clan";
    meta.description = "Phase 0: Architectural validation + infrastructure deployment";

    # The fleet domain: a machine's clan default target and its sshd host
    # certificate name derive from it.
    meta.domain = config.flake.lib.fleet.domain;

    # Pass inputs to all machines via specialArgs
    specialArgs = { inherit inputs; };

    # Provide pre-configured nixpkgs with allowUnfree enabled
    # Clan will use these instead of creating fresh instances from raw nixpkgs
    # See: modules/nixpkgs/per-system.nix for allowUnfree configuration
    pkgsForSystem = system: inputs.self.legacyPackages.${system} or null;

    # Stays empty: clan resolves a named plugin in clan-core's own nixpkgs and
    # puts it ahead of the caller's PATH (age-plugin-yubikey 0.5.1 there has
    # no post-quantum mode), and a flake-reference entry never reaches sops.
    # The plugins come from the person's PATH instead.
    secrets.age.plugins = [ ];
  };
}
