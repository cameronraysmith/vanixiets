# checks.x86_64-linux.structure-skipped-paths: import-tree loads no .nix file
# whose path under modules/ has a part that begins with an underscore, and
# nothing says so. So no .nix file here has such a name, under modules/ or
# elsewhere: code that several modules share is a module that sets a value in
# flake.lib, and a program is a package.
#
# It also holds Nix code to one place: beside modules/, a file or directory at
# the root holds .nix files only when `places` names it with its reason. The
# .nix files of kubernetes/ are listed one by one, because that folder is to be
# emptied: a new one fails, and a file that has moved leaves the list.
{ self, lib, ... }:
let
  judge =
    { files, ... }:
    map (path: "${path} has a part that begins with an underscore, so import-tree would not load it") (
      lib.filter (path: lib.any (lib.hasPrefix "_") (lib.splitString "/" path)) files
    );

  places = {
    "bun.nix" = "generated from bun.lock by bun2nix";
    "flake.nix" = "the flake";
    "kubernetes" =
      "modules of easykubenix and nixidy and a function, not flake-parts modules; each is to become a named module of the class `kubernetes`, as modules/kubernetes/cilium is";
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

  moduleFiles = nixFilesAt "modules" "directory";

  # The .nix files outside modules/, by the root entry that holds them.
  outside = lib.filterAttrs (_: files: files != [ ]) (
    lib.mapAttrs nixFilesAt (removeAttrs (builtins.readDir ../../..) [ "modules" ])
  );

  allFiles = moduleFiles ++ lib.concatLists (lib.attrValues outside);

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
            files = allFiles;
            problems = 0;
          };
          skippedFile = {
            files = allFiles ++ [ "modules/clusters/_helper.nix" ];
            problems = 1;
          };
          skippedFolder = {
            files = allFiles ++ [ "pkgs/by-name/fixture/_parts/default.nix" ];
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
            assertion = lib.elem "modules/checks/structure/skipped-paths.nix" moduleFiles;
            message = "the walk through modules/ does not find this file";
          }
        ];
      };
    };
}
