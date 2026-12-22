{ ... }:
{
  flake.modules.homeManager.languages =
    { pkgs, ... }:
    {
      home.packages = with pkgs; [
        elan
        idris2
        idris2Packages.idris2Lsp
        lean-language-server
        rocq-core
      ];
    };
}
