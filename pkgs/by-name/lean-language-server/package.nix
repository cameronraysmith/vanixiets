# `lake` is deliberately not a runtime input: it is the caller's, a dev shell's
# or elan's proxy, so that the server is the Lean version the project pins.
{
  lib,
  writers,
  gitMinimal,
}:
(writers.writePython3Bin "lean-language-server" {
  flakeIgnore = [ "E501" ];
  makeWrapperArgs = [
    "--suffix"
    "PATH"
    ":"
    (lib.makeBinPath [ gitMinimal ])
  ];
} (builtins.readFile ./lean_language_server.py)).overrideAttrs
  {
    meta = {
      description = "Run `lake serve` in the Lake project at, above or below the current directory, passing on a file's diagnostics once Lean has finished it";
      license = lib.licenses.asl20;
      mainProgram = "lean-language-server";
    };
  }
