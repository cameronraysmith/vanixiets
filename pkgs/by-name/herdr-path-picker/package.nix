{
  lib,
  stdenv,
  writeShellApplication,
  bash,
  bat,
  clipboard-jh,
  coreutils,
  fd,
  fzf,
  jq,
}:
writeShellApplication {
  name = "herdr-path-picker";
  runtimeInputs = [
    bash
    bat
    coreutils
    fd
    fzf
    jq
  ]
  ++ lib.optional stdenv.hostPlatform.isDarwin clipboard-jh;
  text = builtins.readFile ./herdr-path-picker.sh;
  meta = {
    description = "Pick file paths with fd and fzf in a herdr popup and type them at the focused pane's cursor";
    license = lib.licenses.asl20;
    mainProgram = "herdr-path-picker";
  };
}
