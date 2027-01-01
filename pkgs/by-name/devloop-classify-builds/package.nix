# devloop-classify-builds: the one-time classification of devloop.ci_build
# rows stored without the repository, the commit or a pull-request number.
# An app, run once on magnetite after each deploy that changes the ci_build
# export query; vmTests.x86_64-linux.perses-greptimedb runs it against its
# fixture.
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
    description = "Write the repository, commit and pull-request number onto devloop.ci_build rows stored without them, from their attribute rows";
    license = lib.licenses.asl20;
    mainProgram = "devloop-classify-builds";
  };
}
