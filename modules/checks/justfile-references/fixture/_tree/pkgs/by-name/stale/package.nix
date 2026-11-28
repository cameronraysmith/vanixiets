{ writeShellApplication, coreutils }:
writeShellApplication {
  name = "stale";
  runtimeInputs = [ coreutils ];
  text = "true";
}
