# flake.lib.caches: the fleet's binary caches and their keys. Must equal
# flake.nix's nixConfig as sets; checks.x86_64-linux.nix-config-caches enforces it.
{
  # A third-party cache stays while it serves something that cache.nixos.org
  # lacks and that would otherwise build from source, to either of:
  # - CI's builders (nixbot on magnetite and the darwin builder on stibnite);
  # - a host or role the fleet declares, whether or not that host is running.
  #
  # Hosts receive what CI builds from the fleet's own cache.
  flake.lib.caches.substituters = [
    "https://cache.nixos.org"
    # sops-install-secrets, python3.14-onnxruntime, nix-index-database and
    # markdown-preview.nvim.
    "https://nix-community.cachix.org"
    # numtide serves the llm-agents packages (codex, omp, droid and more,
    # several releases a week) and iets; clan serves nix-grpc-store
    # and its plugin, zerotierone for darwin and niks3. Both advertise priority
    # 30, ahead of cache.nixos.org, which would send every nixpkgs lookup to
    # them first.
    "https://cache.numtide.com?priority=42"
    "https://cache.clan.lol?priority=42"
    "https://cache.scientistexperience.net?priority=45"
    # The NixOS CUDA team's cache of CUDA-enabled builds, which
    # cache.nixos.org does not carry because they are unfree. This cache
    # serves the CUDA libraries, NCCL, magma and triton-cuda that torch with
    # cudaSupport (modules/nixos/nvidia.nix) needs. A GPU host such as
    # scheelite therefore substitutes them instead of building. The cache
    # advertises priority 50, behind cache.nixos.org's 40, so it needs no
    # explicit priority.
    "https://cache.nixos-cuda.org"
    # Serves harmonia. Its module builds harmonia with the host's pkgs, so a hit
    # depends on our nixpkgs matching the one this cache built from, not on the
    # harmonia input's nixpkgs. Also radicle-node, nix-tarmac and tincd.
    "https://cache.thalheim.io?priority=55"
  ];

  flake.lib.caches.publicKeys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    "cache.clan.lol-1:3KztgSAB5R1M+Dz7vzkBGzXdodizbgLXGXKXlcQLA28="
    "cache.scientistexperience.net-1:N9ZeWasooJLXEwaN+rd4MMyBuGpAtcUAXrEUPBT5cXI="
    "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
    "cache.thalheim.io-1:R7msbosLEZKrxk/lKxf9BTjOOH7Ax3H0Qj0/6wiHOgc="
  ];
}
