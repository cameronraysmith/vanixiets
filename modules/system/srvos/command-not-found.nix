{
  flake.modules.nixos.base-command-not-found = {
    # nixpkgs turns this on wherever its source carries the program database,
    # as the channel tarballs do. srvos' server module turns it off, but a
    # host without that module would have it.
    programs.command-not-found.enable = false;
  };
}
