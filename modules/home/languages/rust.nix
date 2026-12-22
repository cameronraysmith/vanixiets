{ ... }:
{
  flake.modules.homeManager.languages =
    { pkgs, lib, ... }:
    {
      home.packages = with pkgs; [
        dioxus-cli
        rustup
        # Over rustup's proxy of the same name, which fails for a toolchain without
        # the rust-analyzer component. Unwrapped, because the wrapped package sets
        # RUST_SRC_PATH to nixpkgs' standard library, where rust-analyzer would
        # otherwise take the one of the project's pinned toolchain.
        (lib.hiPrio rust-analyzer-unwrapped)
      ];
    };
}
