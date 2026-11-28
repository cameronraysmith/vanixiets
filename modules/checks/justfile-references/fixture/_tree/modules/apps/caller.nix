{ pkgs, ... }:
pkgs.writeShellApplication {
  name = "caller";
  runtimeInputs = [
    pkgs.coreutils
    pkgs.just
  ];
  text = "just lint";
}
