# Held back: wezterm compiles its own copy of cairo, whose
# cairo-image-source.c passes a `pixman_image_t **` where a `void **` is
# declared. LLVM 23 on Darwin makes that an error. Both are pointers to
# pointers, so the check is turned back into a warning.
# Open: when nixpkgs' wezterm builds on Darwin, where Hydra fails in the same
# way (hydra.nixos.org/job/nixpkgs/trunk/wezterm.aarch64-darwin).
# Next (CAM-170): once it does, delete this file and its overlayOrder entry.
{ ... }:
{
  nixpkgsOverlaysByName.wezterm = [
    (
      _final: prev:
      prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
        wezterm = prev.wezterm.overrideAttrs (old: {
          env = (old.env or { }) // {
            NIX_CFLAGS_COMPILE = (old.env.NIX_CFLAGS_COMPILE or "") + " -Wno-error=incompatible-pointer-types";
          };
        });
      }
    )
  ];
}
