{
  lib,
  writeShellApplication,
  coreutils,
  git,
  vanixiets-root,
  gnugrep,
  gnused,
  jq,
  nix,
  nix-fast-build,
  inputs,
}:
writeShellApplication {
  name = "vanixiets-check";
  # The evaluator is the host's nix-eval-jobs (iets or stock, lock-wrapped on the
  # hosts with an evaluation lock) and its nix-eval-jobs-stock, read from PATH, so
  # neither is declared here: one taken from the store would take no lock
  # (AGENTS.md, Evaluators). The declared commands still come first on PATH.
  inheritPath = true;
  runtimeInputs = [
    coreutils
    git
    vanixiets-root
    gnugrep
    gnused
    jq
    nix
    nix-fast-build
  ];
  runtimeEnv = {
    VANIXIETS_CHECK_IFD_JQ = "${./ifd-errors.jq}";
    FLEET_DOMAIN = inputs.self.lib.fleet.domain;
  };
  text = builtins.readFile ./vanixiets-check.sh;
  meta = {
    description = "Build, evaluate and preview the flake's checks and configurations: fast, ifd, uncached, uncached-machine, identity, flake";
    license = lib.licenses.asl20;
    mainProgram = "vanixiets-check";
  };
}
