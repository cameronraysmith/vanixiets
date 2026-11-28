{
  writeShellApplication,
  coreutils,
  justfile-tools,
}:
writeShellApplication {
  name = "clean";
  # just is not listed here
  runtimeInputs = [
    coreutils
    justfile-tools
  ];
  text = "true";
}
