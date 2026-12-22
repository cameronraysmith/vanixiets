{ ... }:
{
  flake.modules.homeManager.languages =
    { pkgs, ... }:
    {
      programs.go.enable = true;
      home.packages = [ pkgs.gopls ];
    };
}
