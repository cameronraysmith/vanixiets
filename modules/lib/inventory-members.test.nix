# nix-unit cases for flake.lib.inventoryMembersIn (modules/lib/inventory-members.nix)
# over a literal four-machine fixture, so a defect in the function cannot
# move the expectation with it. The cases are:
# - a role's named members;
# - a role's tagged members;
# - the `all` tag;
# - a role with neither named nor tagged members;
# - a machine both named and tagged, listed once.
{ config, inputs, ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      system,
      ...
    }:
    let
      check = config.flake.lib.mkEvalCheck pkgs {
        name = "inventory-members";
        testFile = pkgs.writeText "inventory-members.tests.nix" ''
          let
            lib = import ${inputs.nixpkgs}/lib;
            inherit
              ((import ${./inventory-members.nix} {
                inherit lib;
                config.flake.clan.inventory.machines = { };
              }).flake.lib
              )
              inventoryMembersIn
              ;

            machines = {
              a = { tags = [ "peer" ]; };
              b = { tags = [ "peer" "gpu" ]; };
              c = { tags = [ ]; };
              d = { };
            };

            instance.roles = {
              named.machines = { d = { }; c = { }; };
              tagged.tags = { gpu = { }; peer = { }; };
              everywhere.tags.all = { };
              empty = { };
              both = {
                machines = { a = { }; };
                tags.peer = { };
              };
            };

            members = inventoryMembersIn machines instance;
          in
          {
            testNamed = {
              expr = members "named";
              expected = [ "c" "d" ];
            };

            testTagged = {
              expr = members "tagged";
              expected = [ "a" "b" ];
            };

            testAll = {
              expr = members "everywhere";
              expected = [ "a" "b" "c" "d" ];
            };

            testNeither = {
              expr = members "empty";
              expected = [ ];
            };

            testDeduplicated = {
              expr = members "both";
              expected = [ "a" "b" ];
            };
          }
        '';
      };
    in
    {
      testSizes.checks = lib.optionalAttrs (system == "x86_64-linux") {
        eval-inventory-members.class = "small";
      };
      checks = lib.optionalAttrs (system == "x86_64-linux") { eval-inventory-members = check; };
    };
}
