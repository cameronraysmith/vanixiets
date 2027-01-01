{
  lib,
  callPackage,
  gawk,
  gh,
  jq,
  writeShellApplication,
}:
let
  gh-queue-open-prs = writeShellApplication {
    name = "gh-queue-open-prs";
    runtimeInputs = [
      gawk
      gh
      jq
    ];
    text = builtins.readFile ./gh-queue-open-prs.sh;
    passthru.tests.cases = callPackage ./test.nix { };
    meta = {
      description = "Report required-check status for open PRs and authorize the merge queue";
      license = lib.licenses.asl20;
      mainProgram = "gh-queue-open-prs";
    };
  };
in
gh-queue-open-prs
