{
  lib,
  writeShellApplication,
  coreutils,
  gnugrep,
}:
writeShellApplication {
  name = "zen-profile-guard";
  runtimeInputs = [
    coreutils
    gnugrep
  ];
  inheritPath = false;
  text = builtins.readFile ./zen-profile-guard.sh;
  meta = {
    description = "Refuse a Zen profile path that no install in the config root's installs.ini opens";
    license = lib.licenses.asl20;
    mainProgram = "zen-profile-guard";
  };
}
