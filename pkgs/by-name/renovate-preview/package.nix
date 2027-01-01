# renovate-preview run [--token-file FILE]: preview Renovate's decisions on the
# working tree (local platform, summary table), without a login of the caller.
# renovate-preview summary <log>: the table of a Renovate JSON log.
{
  lib,
  path,
  callPackage,
  writers,
  symlinkJoin,
  makeWrapper,
}:
let
  # Called by path: `renovate` in this scope is pkgs/by-name/renovate, which is
  # packaged for x86_64-linux only. This is nixpkgs' Renovate, the dev shell's.
  renovate = callPackage (path + "/pkgs/by-name/re/renovate/package.nix") { };

  unwrapped = writers.writePython3Bin "renovate-preview" {
    flakeIgnore = [ "E501" ];
  } (builtins.readFile ./renovate_preview.py);
in
symlinkJoin {
  name = "renovate-preview";
  paths = [ unwrapped ];
  nativeBuildInputs = [ makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/renovate-preview \
      --prefix PATH : ${lib.makeBinPath [ renovate ]}
  '';
  # The checks need no Renovate; they build this alone.
  passthru = { inherit unwrapped; };
  meta = {
    description = "Preview Renovate's decisions on the working tree, without a login";
    license = lib.licenses.asl20;
    mainProgram = "renovate-preview";
  };
}
