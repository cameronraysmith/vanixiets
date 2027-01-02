# Repair a broken package

After an update a program no longer builds, and the checks or your activation stop.
Your computer still runs what it ran before, so there is time to choose a repair.

| What you see | Repair |
|---|---|
| one program does not build | [Take it from the stable channel](#take-it-from-the-stable-channel) |
| it builds, and only its own tests fail | [Leave out its tests](#leave-out-its-tests) |
| its project has a repair that is not released | [Apply a patch](#apply-a-patch) |
| many programs are broken | [Go back to the inputs before](#go-back-to-the-inputs-before) |
| `hash mismatch` | [A hash does not match](#a-hash-does-not-match) |

First find the program that is at fault, the first one in the log that fails, and build it alone:

```bash
nix build -L .#legacyPackages.aarch64-darwin.<package>
```

On Linux, write `x86_64-linux`.
Whether others have the same trouble shows at `https://hydra.nixos.org/job/nixpkgs/trunk/<package>.<system>`.

## Take it from the stable channel

Name the package in `modules/nixpkgs/overlays/stable-fallbacks.nix`, in the part for all systems, for Macs or for Linux:

```nix
// (prev.lib.optionalAttrs prev.stdenv.hostPlatform.isDarwin {
  # https://hydra.nixos.org/job/nixpkgs/trunk/<package>.aarch64-darwin
  # Remove when the build there succeeds again.
  inherit (final.stable) <package>;
})
```

## Leave out its tests

Write a file `modules/nixpkgs/overlays/<package>.nix`:

```nix
{ ... }:
{
  nixpkgsOverlaysByName.<package> = [
    (final: prev: {
      # Its tests fail with clang 21: <address of the report>. Remove when that is closed.
      <package> = prev.<package>.overrideAttrs { doCheck = false; };
    })
  ];
}
```

Then add `"<package>"` to the list `overlayOrder` in `modules/nixpkgs/compose.nix`.
Without that, every evaluation fails with `missing from overlayOrder`.

Do this only if you know why the tests fail, because they may be right.

## Apply a patch

The same file, with the patch in place of `doCheck`:

```nix
<package> = prev.<package>.overrideAttrs (old: {
  patches = (old.patches or [ ]) ++ [
    (final.fetchpatch {
      url = "https://github.com/<owner>/<project>/pull/<number>.patch";
      hash = "";
    })
  ];
});
```

Build it, and copy the hash that the error prints after `got:`.
The patch has to be for the program's own source.
If the repair is a change in Nixpkgs, write the same change into `overrideAttrs`.

## Go back to the inputs before

`flake.lock` holds the exact version of everything that we build on.
Find the last commit with which all was well, and take its file:

```bash
git log --oneline -10 -- flake.lock
git restore --source <commit> -- flake.lock
```

Do not run `nix flake update` afterwards, because that brings the broken versions back.

## A hash does not match

The download is not what it was when somebody wrote the hash down.
For a package that you are changing, that is expected: copy the hash after `got:`.
Otherwise find out first why it changed, because the file may have been replaced by somebody else.
`nix flake update` is no repair for this.

## Check and propose it

```bash
nix build -L .#legacyPackages.aarch64-darwin.<package>
nix build .#darwinConfigurations.<hostname>.system
```

Then [propose the change](work-on-a-change.md), and say in the commit message when the repair can go.
Your Mac takes it with `just activate`.
