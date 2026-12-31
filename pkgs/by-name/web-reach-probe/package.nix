{
  lib,
  writeShellApplication,
  coreutils,
  curl,
  diffutils,
  dig,
  findutils,
  gnugrep,
  jq,
}:
writeShellApplication {
  name = "web-reach-probe";
  runtimeInputs = [
    coreutils
    curl
    diffutils
    dig
    findutils
    gnugrep
    jq
  ];
  text = builtins.readFile ./web-reach-probe.sh;
  meta = {
    description = "Probe each web service as a visitor, and each mesh-only one from outside the mesh, and write Prometheus metrics";
    license = lib.licenses.mit;
    mainProgram = "web-reach-probe";
  };
}
