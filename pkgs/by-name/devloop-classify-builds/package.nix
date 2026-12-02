# devloop-classify-builds: the one-time classification of devloop.ci_build
# rows stored before the build export carried the repository. An app, run
# once on magnetite after deploy; vmTests.x86_64-linux.perses-greptimedb runs
# it against its fixture.
{
  lib,
  writeShellApplication,
  coreutils,
  curl,
  jq,
}:
writeShellApplication {
  name = "devloop-classify-builds";
  runtimeInputs = [
    coreutils
    curl
    jq
  ];
  text = builtins.readFile ./devloop-classify-builds.sh;
  meta = {
    description = "Write the repository onto devloop.ci_build rows stored without one, from their attribute rows";
    license = lib.licenses.mit;
    mainProgram = "devloop-classify-builds";
  };
}
