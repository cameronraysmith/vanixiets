# Held back: nix-tarmac and nix-grpc-store build a Nix of 22 November from
# nixpkgs' packaging of Nix's main branch. That packaging follows a source of
# 20 December: it passes libgit2 2, and libsodium only to an older source. It
# takes theirs, 2.37.0pre20261122, for a newer one because of the ".0". This
# compares without the ".0" and gives an older source libsodium and libgit2 1.
# Open: when both inputs' nix-git.json names a source from 20 December or later.
# Next (CAM-170): then delete this file and its overlayOrder entry. For such a
# source it already changes nothing.
{ ... }:
{
  nixpkgsOverlaysByName.nix-git = [
    (final: prev: {
      nixVersions = prev.nixVersions.extend (
        _: prevVersions: {
          nixComponents_git = prevVersions.nixComponents_git.overrideScope (
            finalScope: prevScope:
            let
              version = builtins.replaceStrings [ "2.37.0pre" ] [ "2.37pre" ] finalScope.version;
              older = version != finalScope.version && prev.lib.versionOlder version "2.37pre20261220";
            in
            {
              libgit2 = if older then final.libgit2 else prevScope.libgit2;
              nix-util = prevScope.nix-util.overrideAttrs (
                old: prev.lib.optionalAttrs older { buildInputs = old.buildInputs ++ [ final.libsodium ]; }
              );
            }
          );
        }
      );
    })
  ];
}
