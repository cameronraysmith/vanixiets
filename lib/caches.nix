# must equal ../flake.nix nixConfig as sets; checks.x86_64-linux.nix-config-caches enforces it
{
  substituters = [
    "https://cache.nixos.org"
    "https://nix-community.cachix.org"
    # Both advertise priority 30, ahead of cache.nixos.org, which would send every
    # nixpkgs lookup to them first.
    "https://cache.numtide.com?priority=42"
    "https://cache.clan.lol?priority=42"
    "https://pyproject-nix.cachix.org"
    "https://catppuccin.cachix.org"
    "https://cache.nixos-cuda.org"
    "https://cache.scientistexperience.net?priority=45"
    "https://cameronraysmith.cachix.org?priority=50"
    # Serves harmonia. Its module builds harmonia with the host's pkgs, so a hit
    # depends on our nixpkgs matching the one this cache built from, not on the
    # harmonia input's nixpkgs.
    "https://cache.thalheim.io?priority=55"
  ];

  publicKeys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    "cache.clan.lol-1:3KztgSAB5R1M+Dz7vzkBGzXdodizbgLXGXKXlcQLA28="
    "pyproject-nix.cachix.org-1:UNzugsOlQIu2iOz0VyZNBQm2JSrL/kwxeCcFGw+jMe0="
    "catppuccin.cachix.org-1:noG/4HkbhJb+lUAdKrph6LaozJvAeEEZj4N732IysmU="
    "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    "cameronraysmith.cachix.org-1:aC8ZcRCVcQql77Qn//Q1jrKkiDGir+pIUjhUunN6aio="
    "cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI="
    "cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="
  ];
}
