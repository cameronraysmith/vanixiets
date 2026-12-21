# runner: the test account on stibnite (flake.fleet.hosts.stibnite.testAccounts,
# lib/test-accounts.nix), a profile that belongs to no person. Its home is
# homeConfigurations."runner@aarch64-darwin", which only runner's own
# standalone activation writes; no host attaches it.
{ config, ... }:
{
  flake.users.runner = {
    meta = {
      fullname = "Test account";
      email = "runner@stibnite.invalid";
      githubUser = null;
      # No age-key bridge: runner's age identity is generated in its own
      # account, in ~/.config/sops/age/keys.txt, and held nowhere else.
      sopsAgeKeyId = null;
      # The login key made for runner, kept in the key store as
      # sops-runner-user-ssh; no age reader is derived from it.
      loginKeys.current = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAX/bpX2yQ7LRxsVNYIOvhYO7TCRP8tUQ8CPUt7t+23+ runner@stibnite test account";
      # A profile on no clan machine: its standalone home configures no signing.
      signingKey = null;
    };

    systems = [ "aarch64-darwin" ];

    aggregates = config.flake.lib.defaultAggregates ++ [
      config.flake.modules.homeManager.mac-defaults
    ];
  };
}
