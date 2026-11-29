# renovate-preview run [true|false]: check a GitHub credential, then preview
# Renovate's decisions on the working tree (local platform, summary table) or,
# given anything but `true`, run it against the real repository after a typed
# confirmation. renovate-preview summary <log>: the table of a Renovate JSON log.
{
  lib,
  path,
  callPackage,
  writers,
  symlinkJoin,
  makeWrapper,
  curl,
  gh,
  sops,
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
      --prefix PATH : ${
        lib.makeBinPath [
          curl
          gh
          renovate
          sops
        ]
      }
  '';
  # The summary needs none of the wrapped commands; its check builds this alone.
  passthru = { inherit unwrapped; };
  meta = {
    description = "Check a GitHub credential and preview Renovate's decisions on the working tree";
    license = lib.licenses.mit;
    mainProgram = "renovate-preview";
  };
}
