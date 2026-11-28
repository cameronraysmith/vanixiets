{
  writeShellApplication,
  just,
  coreutils,
}:
writeShellApplication {
  name = "excepted";
  runtimeInputs = [
    just
    coreutils
  ];
  text = "just lint";
}
