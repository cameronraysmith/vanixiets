# update-package: realize-pin for a package with pkgs/by-name/<package>/pin.json,
# its updateScript otherwise. Run from the repository root by
# `just nix update-package <package> [version]`; both paths evaluate the
# working copy's flake. checks.x86_64-linux.update-package runs it with a
# stub nix over fixture packages (modules/checks/update-package.nix).
{
  lib,
  writeShellApplication,
  nix,
}:
writeShellApplication {
  name = "update-package";
  runtimeInputs = [ nix ];
  text = builtins.readFile ./update-package.sh;
  meta = {
    description = "Realize a pinned package's version with realize-pin, or run an unpinned package's updateScript";
    license = lib.licenses.asl20;
    mainProgram = "update-package";
  };
}
