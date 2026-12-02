# The language servers agents (omp's lsp tool) and editors find on PATH, one
# per language this repository holds, the JSON server omp's registry names,
# and deno, whose `deno fmt` formats Markdown. Every home importing
# engineering-tools takes them, and the development shell
# (modules/devshells/default.nix) takes the same list. Markdown is
# markdown-oxide: marksman needs dotnet and Swift, which Hydra does not cache
# for aarch64-darwin.
{ config, ... }:
let
  modules = config.flake.modules;
  packages = config.flake.lib.languageServerPackages;
in
{
  # denoFmt is pkgs/by-name/deno-fmt, which the devshell's perSystem pkgs
  # does not carry; a home's pkgs has it through the overlay.
  flake.lib.languageServerPackages =
    { pkgs, denoFmt }:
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
    ];

  flake.modules.homeManager = {
    language-servers =
      { pkgs, ... }:
      {
        key = "vanixiets/language-servers-home-module";
        home.packages = packages {
          inherit pkgs;
          denoFmt = pkgs.deno-fmt;
        };
      };

    engineering-tools.imports = [ modules.homeManager.language-servers ];
  };
}
