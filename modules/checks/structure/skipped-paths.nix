# checks.x86_64-linux.structure-skipped-paths: import-tree loads no path under
# modules/ with an underscore at the start of any part, so what lies there is no
# typed module and nothing says so. Each such path is named here with its
# reason; one without an entry fails, and so does an entry without its path.
# Below a skipped directory nothing is listed. A reason that ends in "to become"
# something names a path that is not meant to stay.
#
# It also holds Nix code to one place: beside modules/, a file or directory at
# the root holds .nix files only when `places` names it with its reason. The
# .nix files of kubernetes/ are listed one by one, because that folder is to be
# emptied: a new one fails, and a file that has moved leaves the list.
{ self, lib, ... }:
let
  toBecomeAModule = "a function that a check imports; to become a module";
  reasons = {
    "_disabled" = "modules parked out of the configuration";
    "checks/_converging-host.nix" = toBecomeAModule;
    "checks/_deploy-target.nix" = toBecomeAModule;
    "checks/_deploying-host.nix" = toBecomeAModule;
    "checks/_fleet-converge-signers.nix" = toBecomeAModule;
    "checks/_fleet-repair-cases.nix" = toBecomeAModule;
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
    "terranix/_install.nix" = "a function that the two terranix modules with machines share";
    "terranix/_secret.nix" = "a function that four terranix modules share; to become a module";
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

  places = {
    "bun.nix" = "generated from bun.lock by bun2nix";
    "flake.nix" = "the flake";
    "kubernetes" =
      "modules of easykubenix and nixidy and a function, not flake-parts modules; each is to become a named module of the class `kubernetes`, as modules/kubernetes/cilium is, or to lie under a skipped name in modules/";
    "pkgs" = "packages, which callPackage finds by their place";
  };

  kubernetesFiles = map (file: "kubernetes/${file}") [
    "clusters/local-k3d/ctlptl.nix"
    "clusters/local-k3d/default.nix"
    "clusters/local/default.nix"
    "modules/argocd/default.nix"
    "modules/cilium/default.nix"
    "modules/cluster-options.nix"
    "modules/default.nix"
    "modules/gateway-api/default.nix"
    "modules/lib/namespace.nix"
    "modules/sops-secrets-operator/default.nix"
    "modules/step-ca/default.nix"
    "nixidy/local-k3d/apps/argocd-route.nix"
    "nixidy/local-k3d/apps/argocd.nix"
    "nixidy/local-k3d/apps/cert-manager.nix"
    "nixidy/local-k3d/apps/cilium.nix"
    "nixidy/local-k3d/apps/cluster-issuer.nix"
    "nixidy/local-k3d/apps/default.nix"
    "nixidy/local-k3d/apps/gateway-api.nix"
    "nixidy/local-k3d/apps/gateway.nix"
    "nixidy/local-k3d/apps/sops-secrets-operator.nix"
    "nixidy/local-k3d/apps/step-ca.nix"
    "nixidy/local-k3d/default.nix"
  ];

  nixFilesAt =
    path: type:
    if type == "directory" then
      lib.concatLists (
        lib.mapAttrsToList (name: nixFilesAt "${path}/${name}") (builtins.readDir (../../.. + "/${path}"))
      )
    else
      lib.optional (lib.hasSuffix ".nix" path) path;

  # The .nix files outside modules/, by the root entry that holds them.
  outside = lib.filterAttrs (_: files: files != [ ]) (
    lib.mapAttrs nixFilesAt (removeAttrs (builtins.readDir ../../..) [ "modules" ])
  );

  judgePlaces =
    { outside, places, ... }:
    map (path: "${path} is Nix code outside modules/, and its root entry has no reason here") (
      lib.concatLists (lib.attrValues (removeAttrs outside (lib.attrNames places)))
    )
    ++ map (name: "${name} has a reason here and holds no .nix file") (
      lib.attrNames (removeAttrs places (lib.attrNames outside))
    );

  judgeKubernetes =
    { files, ... }:
    map (
      path: "${path} is new: this folder is to be emptied, not added to; it holds ${places.kubernetes}"
    ) (lib.subtractLists kubernetesFiles files)
    ++ map (path: "${path} is listed here and does not exist; remove it from the list") (
      lib.subtractLists files kubernetesFiles
    );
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
          rootPlaces = {
            judge = judgePlaces;
            inherit outside places;
            problems = 0;
          };
          newPlace = {
            judge = judgePlaces;
            outside = outside // {
              lib = [ "lib/helper.nix" ];
            };
            inherit places;
            problems = 1;
          };
          placeGone = {
            judge = judgePlaces;
            outside = removeAttrs outside [ "kubernetes" ];
            inherit places;
            problems = 1;
          };
          kubernetesFolder = {
            judge = judgeKubernetes;
            files = outside.kubernetes;
            problems = 0;
          };
          kubernetesFileAdded = {
            judge = judgeKubernetes;
            files = outside.kubernetes ++ [ "kubernetes/modules/helper.nix" ];
            problems = 1;
          };
          kubernetesFileGone = {
            judge = judgeKubernetes;
            files = lib.tail outside.kubernetes;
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
