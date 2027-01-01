{
  lib,
  writeShellApplication,
  just,
  jq,
}:
writeShellApplication {
  name = "justfile-reference";
  runtimeInputs = [
    just
    jq
  ];
  runtimeEnv.JUSTFILE_REFERENCE_JQ = "${./justfile-reference.jq}";
  text = builtins.readFile ./justfile-reference.sh;
  meta = {
    description = "Generate the justfile recipe reference page from just --dump";
    license = lib.licenses.asl20;
    mainProgram = "justfile-reference";
  };
}
