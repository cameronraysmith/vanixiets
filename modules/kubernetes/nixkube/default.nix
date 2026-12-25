# nixkube, which mounts store paths into pods and has the nodes fetch them from
# the cluster's cache. nixkube.yaml is generated, so that no evaluation reads
# nixkube; whether it is what its commit gives, only regenerate-nixkube shows.
_: {
  flake.modules.kubernetes.nixkube =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    let
      manifest = builtins.readFile ./nixkube.yaml;
      pinned = map (pin: "${pin.imageName}:${pin.finalImageTag}") (lib.importJSON ../images.json);
      named = map lib.head (lib.filter lib.isList (builtins.split "\"image\":\"([^\"]+)\"" manifest));
      missing = lib.subtractLists pinned named;
    in
    {
      units.nixkube = {
        timeout = "5m";
        files."nixkube.yaml" =
          lib.throwIf (missing != [ ])
            "nixkube asks for ${lib.concatStringsSep ", " missing}, not in modules/kubernetes/images.json"
            (
              pkgs.writeText "nixkube.yaml" (
                lib.replaceStrings [ "@cacheUrl@" "@cachePublicKey@" ] [ config.cache.url config.cache.publicKey ]
                  manifest
              )
            );
      };
    };

  # Its images are erofs images.
  flake.modules.nixos.cluster-nixkube.boot.kernelModules = [ "erofs" ];
}
