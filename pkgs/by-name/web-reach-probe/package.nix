{
  lib,
  writeShellApplication,
  coreutils,
  curl,
  diffutils,
  dig,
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
    gnugrep
    jq
  ];
  text = builtins.readFile ./web-reach-probe.sh;
  meta = {
    description = "Write what a stranger and a mesh member get from each mesh-only web service as Prometheus text";
    license = lib.licenses.mit;
    mainProgram = "web-reach-probe";
  };
}
