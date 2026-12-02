# Test accounts: flake.fleet.hosts.<host>.testAccounts.<account>, one record
# per account on a Mac that belongs to no person and is used by hand to try a
# home configuration or an application from a fresh start. The option merges
# into lib/hosts.nix's host submodule, as lib/host-users.nix merges `users`.
# A test account is never an attachment: it activates its own standalone
# home. Reading the option throws, naming the field and the constraint; the
# uid's uniqueness is judged on the evaluated host (darwin/test-accounts.nix),
# since attachments are not a host's only accounts.
{ config, lib, ... }:
let
  inherit (lib) types;
  flakeConfig = config;

  testAccountsModule =
    { name, config, ... }:
    let
      host = config;
      where = "flake.fleet.hosts.${name}.testAccounts";
    in
    {
      options.testAccounts = lib.mkOption {
        type = types.attrsOf (
          types.submodule {
            options.uid = lib.mkOption {
              type = types.ints.positive;
              description = "The account's uid on the host.";
            };
          }
        );
        default = { };
        apply =
          accounts:
          let
            check =
              account:
              let
                at = "${where}.${account}";
                profile = flakeConfig.flake.users.${account} or null;
              in
              assert lib.assertMsg (
                host.class == "darwin"
              ) "${at}: set on a ${host.class} host; only a darwin host has a test account";
              assert lib.assertMsg (!(host.users ? ${account}))
                "${at}: ${account} is also an attachment of ${name} (flake.fleet.hosts.${name}.users.${account}); a test account is never attached";
              assert lib.assertMsg (profile != null) "${at}: ${account} is not a flake.users key";
              assert lib.assertMsg (lib.elem host.system profile.systems)
                "${at}: flake.users.${account}.systems (${builtins.toJSON profile.systems}) lacks ${host.system}, so the account has no standalone home on ${name}";
              true;
          in
          assert lib.all check (lib.attrNames accounts);
          accounts;
        description = "The host's test accounts, keyed by account name (a flake.users key with a standalone home for the host's system, never an attachment).";
      };
    };
in
{
  options.flake.fleet.hosts = lib.mkOption {
    type = types.attrsOf (types.submodule testAccountsModule);
  };

  config.flake.fleet.hosts.stibnite.testAccounts.runner.uid = 502;

  # Every test account as { host; account; uid; }, sorted by host and then
  # account.
  config.flake.lib.testAccounts = lib.concatLists (
    lib.mapAttrsToList (
      host: h:
      lib.mapAttrsToList (account: a: {
        inherit host account;
        inherit (a) uid;
      }) h.testAccounts
    ) config.flake.fleet.hosts
  );
}
