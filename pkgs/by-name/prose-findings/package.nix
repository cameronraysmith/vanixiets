{
  lib,
  writers,
  git,
  prose-gate,
}:
(writers.writePython3Bin "prose-findings" {
  flakeIgnore = [ "E501" ];
  makeWrapperArgs = [
    "--prefix"
    "PATH"
    ":"
    (lib.makeBinPath [
      git
      prose-gate
    ])
  ];
} (builtins.readFile ./prose_findings.py)).overrideAttrs
  {
    meta = {
      description = "Print the prose gate's findings in the tree of a commit, and their number by area";
      license = lib.licenses.asl20;
      mainProgram = "prose-findings";
    };
  }
