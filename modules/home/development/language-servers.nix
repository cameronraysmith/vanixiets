# The language servers agents (omp's lsp tool) and editors find on PATH for
# the languages this repository holds, the JSON server omp's registry names,
# and deno, whose `deno fmt` formats Markdown. Every home importing
# engineering-tools takes them, and the development shell
# (modules/devshells/default.nix) takes the same list. A server that must match
# a compiler (Rust, OCaml, Go, Lean) is beside that compiler in
# modules/home/languages/ instead. modules/home/ai/omp/language-servers.nix
# declares the servers omp's registry lacks.
{ config, ... }:
let
  modules = config.flake.modules;
  packages = config.flake.lib.languageServerPackages;
in
{
  # denoFmt and likec4 are pkgs/by-name packages, which the devshell's perSystem
  # pkgs does not carry; a home's pkgs has them through the overlay.
  flake.lib.languageServerPackages =
    {
      pkgs,
      denoFmt,
      likec4,
    }:
    [
      pkgs.nixd
      pkgs.bash-language-server
      pkgs.shellcheck
      pkgs.shfmt
      pkgs.yaml-language-server
      pkgs.tombi
      pkgs.markdown-oxide
      denoFmt
      pkgs.basedpyright
      pkgs.typescript
      pkgs.vscode-langservers-extracted
      likec4
      pkgs.just-lsp
      pkgs.lua-language-server
      pkgs.texlab
      pkgs.tinymist
    ];

  flake.modules.homeManager = {
    language-servers =
      { pkgs, ... }:
      {
        key = "vanixiets/language-servers-home-module";
        home.packages = packages {
          inherit pkgs;
          inherit (pkgs) likec4;
          denoFmt = pkgs.deno-fmt;
        };
      };

    engineering-tools.imports = [ modules.homeManager.language-servers ];
  };
}
