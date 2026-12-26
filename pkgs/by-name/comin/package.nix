# comin, the agent that converges a host to the `deploy` branch, built from the
# pinned comin input's own package expression with the fleet's nixpkgs.
# Upstream publishes no binary cache, and its flake's package would bring a
# second nixpkgs and Go toolchain into every converging host's closure; built
# here, it shares the fleet's and reaches the hosts from the fleet's cache.
{
  inputs,
  callPackage,
}:
callPackage "${inputs.comin}/nix/package.nix" { }
