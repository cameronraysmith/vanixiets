{ ... }:
{
  flake.modules.darwin.zeditor =
    { pkgs, ... }:
    {
      environment.systemPackages = [ pkgs.zeditor ];
    };
}
