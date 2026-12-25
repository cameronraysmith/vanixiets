# k3s's own volumes, directories on the node's disk, for pods that keep files. A
# server runs the provisioner unless its `disable` names `local-storage`, so
# this part only preloads the images.
{ config, ... }:
let
  inherit (config.flake.lib) pinnedImages;
in
{
  flake.modules.nixos.cluster-local-path =
    { pkgs, ... }:
    {
      services.k3s.images = pinnedImages pkgs ./images.json;
    };
}
