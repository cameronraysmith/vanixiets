# flake.lib.pinnedImages pkgs file: the container images a JSON file pins by
# digest, for services.k3s.images, so that a node starts without a registry.
# images.json holds those of k3s itself, Flux with its operator, and nixkube. checkPins values file x
# is x, unless Cilium's chart moved on without the pins in file.
{ lib, ... }:
{
  flake.lib.checkPins =
    values: file:
    let
      stale = lib.filter (pin: !lib.hasInfix "\"${pin.finalImageTag}\"" (builtins.readFile values)) (
        lib.importJSON file
      );
    in
    lib.throwIf (stale != [ ])
      "${toString file} pins ${
        lib.concatMapStringsSep ", " (pin: "${pin.imageName}:${pin.finalImageTag}") stale
      }, which the chart no longer names";

  flake.lib.pinnedImages =
    pkgs: file:
    let
      inherit (pkgs.stdenv) hostPlatform;
    in
    map (
      pin:
      pkgs.dockerTools.pullImage {
        inherit (pin) imageName imageDigest finalImageTag;
        hash = pin.hashes.${hostPlatform.system};
        finalImageName = pin.imageName;
        os = "linux";
        arch = hostPlatform.go.GOARCH;
      }
    ) (pkgs.lib.importJSON file);
}
