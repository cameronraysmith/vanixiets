{
  lib,
  writers,
  makeWrapper,
  symlinkJoin,
  bash,
  bun,
  coreutils,
  git,
  nix,
}:
let
  unwrapped = writers.writePython3Bin "bun-deps" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./bun_deps.py);
in
symlinkJoin {
  name = "bun-deps";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  # PATH is set, not prefixed: bun, nix and git are the commands it runs, bash
  # and coreutils serve the lifecycle scripts `bun update` and `bun install` run.
  postBuild = ''
    wrapProgram $out/bin/bun-deps \
      --set PATH ${
        lib.makeBinPath [
          bash
          bun
          coreutils
          git
          nix
        ]
      }
  '';
  passthru = { inherit unwrapped; };
  meta = {
    description = "Keep the workspace's bun dependencies within Renovate's version holds: print, check and re-pin holds, re-pin playwright, bump";
    license = lib.licenses.asl20;
    mainProgram = "bun-deps";
  };
}
