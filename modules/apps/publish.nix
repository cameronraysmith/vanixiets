# nix run .#publish -- <change> <bookmark> <title> [lead-file] [--hold] [--wait]
# nix run .#rebuild-join -- <join>
# Usage: pkgs/by-name/vanixiets-publish/README.md.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.publish = {
        type = "app";
        program = lib.getExe' config.packages.vanixiets-publish "publish";
        meta.description = "Push a jj change, open its pull request with a body from its commits, and enqueue it";
      };
      apps.rebuild-join = {
        type = "app";
        program = lib.getExe' config.packages.vanixiets-publish "rebuild-join";
        meta.description = "Rebase a development join onto main@origin and the chains not yet in main";
      };
    };
}
