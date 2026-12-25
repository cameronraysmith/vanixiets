# Writes nixkube's manifest and image pins anew: regenerate.sh says how. The
# expression it evaluates reads nixkube from the internet, so nothing else may.
{
  writeShellApplication,
  coreutils,
  git,
  vanixiets-root,
  gnugrep,
  gnused,
  jq,
  nix,
  nix-prefetch-docker,
  skopeo,
}:
writeShellApplication {
  name = "regenerate-nixkube";
  runtimeInputs = [
    coreutils
    git
    vanixiets-root
    gnugrep
    gnused
    jq
    nix
    nix-prefetch-docker
    skopeo
  ];
  runtimeEnv.render = ./render.nix;
  text = builtins.readFile ./regenerate.sh;
}
