# k3s's own load balancer, which gives a Service of type LoadBalancer the nodes'
# addresses. A server runs it unless its `disable` names it, so this part only
# preloads its image.
{ config, ... }:
let
  inherit (config.flake.lib) pinnedImages;
in
{
  flake.modules.nixos.cluster-servicelb =
    { pkgs, ... }:
    {
      services.k3s.images = pinnedImages pkgs ./images.json;
    };
}
