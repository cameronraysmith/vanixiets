{
  lib,
  writeShellApplication,
  coreutils,
  findutils,
  jq,
  nix,
}:
writeShellApplication {
  name = "apm-skills-index";
  runtimeInputs = [
    coreutils
    findutils
    jq
    nix
  ];
  inheritPath = false;
  text = builtins.readFile ./apm-skills-index.sh;
  meta = {
    description = "Print or write pkgs/by-name/apm-skills-compose/skills.json, the skill index the compose's tree oracle checks";
    license = lib.licenses.asl20;
    mainProgram = "apm-skills-index";
  };
}
