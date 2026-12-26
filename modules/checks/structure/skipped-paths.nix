# checks.x86_64-linux.structure-skipped-paths: import-tree loads no path under
# modules/ with an underscore at the start of any part, so what lies there is no
# typed module and nothing says so. Each such path is named here with its
# reason; one without an entry fails, and so does an entry without its path.
# Below a skipped directory nothing is listed. A reason that ends in "to become"
# something names a path that is not meant to stay.
{ self, lib, ... }:
let
  toBecomeAModule = "a function that a check imports; to become a module";
  reasons = {
    "_disabled" = "modules parked out of the configuration";
    "checks/_converging-host.nix" = toBecomeAModule;
    "checks/_deploy-target.nix" = toBecomeAModule;
    "checks/_deploying-host.nix" = toBecomeAModule;
    "checks/_fleet-converge-signers.nix" = toBecomeAModule;
    "checks/_machine-key-rule.nix" = toBecomeAModule;
    "checks/_moved-source.nix" = toBecomeAModule;
    "checks/_private-forge.nix" = "a program for checks and a runtime test; to become a package";
    "checks/justfile-references/fixture/_tree" = "a fixture's data";
    "clan/services/otel-collector/_shared.nix" =
      "bindings that three modules of one service share; to become a module";
    "lib/_pins.nix" =
      "the package pin type, for flake.lib and for the packages, which get no flake arguments";
    "lib/_pins.test.nix" = "nix-unit cases that a check runs over lib/_pins.nix";
    "lib/_plugin-groups.nix" = "values for flake.lib, which three packages read too";
    "lib/_fleet-source.nix" = "values for flake.lib, which a package reads too";
    "lib/secret-rotation/_activation-floor.nix" = "a value that two packages read";
  };

  skippedIn =
    directory:
    let
      walk =
        prefix:
        lib.concatLists (
          lib.mapAttrsToList (
            name: type:
            if lib.hasPrefix "_" name then
              [ "${prefix}${name}" ]
            else if type == "directory" then
              walk "${prefix}${name}/"
            else
              [ ]
          ) (builtins.readDir (directory + "/${prefix}"))
        );
    in
    walk "";

  judge =
    { paths, named, ... }:
    map (path: "modules/${path} is skipped by import-tree and has no reason here") (
      lib.subtractLists (lib.attrNames named) paths
    )
    ++ map (path: "modules/${path} has a reason here and does not exist") (
      lib.subtractLists paths (lib.attrNames named)
    );
  paths = skippedIn ../..;
in
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks.structure-skipped-paths = {
        class = "medium";
        measured = false;
      };
      checks.structure-skipped-paths = self.lib.mkJudgeCheck pkgs {
        name = "structure-skipped-paths";
        inherit judge;
        cases = {
          tree = {
            inherit paths;
            named = reasons;
            problems = 0;
          };
          newPath = {
            paths = paths ++ [ "clusters/_helper.nix" ];
            named = reasons;
            problems = 1;
          };
          pathGone = {
            paths = lib.tail paths;
            named = reasons;
            problems = 1;
          };
        };
        assertions = [
          {
            assertion = lib.any (lib.hasSuffix "/_tree") paths && lib.any (lib.hasSuffix ".nix") paths;
            message = "the walk finds no skipped directory or no skipped file: ${builtins.toJSON paths}";
          }
        ];
      };
    };
}
