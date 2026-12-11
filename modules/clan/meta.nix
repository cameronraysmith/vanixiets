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
  };
}
