# Zed's command on a Mac, where Homebrew installs the app itself. It has the
# name that nixpkgs' zed-editor gives the command on Linux.
# It builds on every system, where it only says that the app is missing.
{
  lib,
  writeShellApplication,
}:
writeShellApplication {
  name = "zeditor";
  text = ''
    app=/Applications/Zed.app/Contents/MacOS/cli
    if [ ! -x "$app" ]; then
      echo "zeditor: Zed.app is not installed in /Applications" >&2
      exit 127
    fi
    exec "$app" "$@"
  '';
  meta = {
    description = "Open files in the Zed.app that Homebrew installed";
    license = lib.licenses.asl20;
    mainProgram = "zeditor";
  };
}
