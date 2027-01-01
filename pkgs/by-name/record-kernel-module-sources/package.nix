{
  lib,
  writeShellApplication,
  coreutils,
  git,
  vanixiets-root,
  nix,
}:
writeShellApplication {
  name = "record-kernel-module-sources";
  runtimeInputs = [
    coreutils
    git
    vanixiets-root
    nix
  ];
  text = builtins.readFile ./record-kernel-module-sources.sh;
  meta = {
    description = "Record the kernel sources pyrite's out-of-tree modules were revalidated against";
    license = lib.licenses.asl20;
    mainProgram = "record-kernel-module-sources";
  };
}
