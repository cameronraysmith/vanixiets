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
    description = "Write what a visitor gets from each web service, and a stranger from each mesh-only one, as Prometheus text";
    license = lib.licenses.mit;
    mainProgram = "web-reach-probe";
  };
}
