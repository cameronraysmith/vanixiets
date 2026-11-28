# Binaries built for generic Linux that Zed and Delta download (Node, language
# servers, agent adapters such as claude-agent-acp) request the interpreter
# /lib64/ld-linux-x86-64.so.2. nix-ld puts a loader there that execs NIX_LD with
# NIX_LD_LIBRARY_PATH; both are session variables, read at the next login.
# nixpkgs' module brings its own library list (zlib, openssl, libstdc++ and
# libgcc_s from stdenv.cc.cc, curl, systemd and others), kept as it is.
{
  flake.modules.nixos.generic-linux-binaries = {
    programs.nix-ld.enable = true;
  };
}
