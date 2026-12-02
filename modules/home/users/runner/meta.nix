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
      # No age-key bridge: runner's age identity is the ssh-to-age form of its
      # own key, written to ~/.config/sops/age/keys.txt by hand.
      sopsAgeKeyId = null;
      # The key made for runner, kept in the key store as sops-runner-user-ssh;
      # .sops.yaml's runner-user anchor is its ssh-to-age image.
      sshKeys = [
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIAX/bpX2yQ7LRxsVNYIOvhYO7TCRP8tUQ8CPUt7t+23+ runner@stibnite test account"
      ];
      # A profile on no clan machine: its standalone home configures no signing.
      signingKey = null;
    };

    systems = [ "aarch64-darwin" ];

    aggregates = config.flake.lib.defaultAggregates ++ [
      config.flake.modules.homeManager.mac-defaults
    ];
  };
}
