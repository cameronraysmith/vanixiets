# home-package-names: the working copy's flake.lib.homePackageNames for one
# system (the current one by default), as key-sorted, indented JSON, so two
# runs diff line by line. Run from the repository root by
# `just nix home-package-names [system]`. checks.x86_64-linux.home-package-names
# runs it with a stub nix (modules/checks/home-package-names.nix).
{
  lib,
  writeShellApplication,
  jq,
  nix,
}:
writeShellApplication {
  name = "home-package-names";
  runtimeInputs = [
    jq
    nix
  ];
  text = builtins.readFile ./home-package-names.sh;
  meta = {
    description = "Print the sorted home.packages names of every home configuration for one system";
    license = lib.licenses.asl20;
    mainProgram = "home-package-names";
  };
}
