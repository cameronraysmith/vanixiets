# home-manager takes a home.file target literally and places a relative one
# under the home directory, so a target written as "~/.config/x" lands in
# $HOME/~/.config/x. No file this configuration manages lives under a
# directory named `~`, so a target with such a component fails evaluation.
{
  flake.modules.homeManager.core =
    { config, lib, ... }:
    let
      tilde = lib.attrNames (
        lib.filterAttrs (
          _: file: file.enable && lib.elem "~" (lib.splitString "/" file.target)
        ) config.home.file
      );
    in
    {
      assertions = [
        {
          assertion = tilde == [ ];
          message = "home.file targets with a literal `~` directory, which home-manager does not expand (write them relative to the home directory or use xdg.configFile): ${lib.concatStringsSep ", " tilde}";
        }
      ];
    };
}
