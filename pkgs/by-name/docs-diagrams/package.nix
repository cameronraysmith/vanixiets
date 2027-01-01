{
  lib,
  writeShellApplication,
  coreutils,
  d2,
  nix,
  svgo,
  typstWithPackages,
}:
writeShellApplication {
  name = "docs-diagrams";
  runtimeInputs = [
    coreutils
    d2
    nix
    svgo
    typstWithPackages
  ];
  inheritPath = false;
  text = builtins.readFile ./docs-diagrams.sh;
  meta = {
    description = "Compile the docs diagrams to optimized SVG, or regenerate the committed fleet map from flake.lib.fleetTopology";
    license = lib.licenses.asl20;
    mainProgram = "docs-diagrams";
  };
}
