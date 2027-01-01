{
  lib,
  writeShellApplication,
  coreutils,
  curl,
  git,
  vanixiets-root,
  gnused,
  openssh,
}:
writeShellApplication {
  name = "cluster-test";
  # nix and, where it exists, nix-build-locked are the host's.
  runtimeInputs = [
    coreutils
    curl
    git
    vanixiets-root
    gnused
    openssh
  ];
  runtimeEnv.VISIT_SCRIPT = ./visit.py;
  text = builtins.readFile ./cluster-test.sh;
  meta = {
    description = "Run a cluster's NixOS test for the computer one sits at, or bring its machines up and leave them running";
    license = lib.licenses.asl20;
    mainProgram = "cluster-test";
  };
}
