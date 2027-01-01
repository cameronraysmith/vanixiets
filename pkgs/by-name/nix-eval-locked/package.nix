# nix-eval-locked: a `nix` that queues its evaluating subcommands,
# `nix eval` and `nix derivation show`, on the host evaluation lock that the
# lock-wrapped `nix-eval-jobs` takes (modules/nixos/nix-eval-lock.nix), and
# runs every other subcommand at once. The lock mechanism is the one that
# wrapper uses, modules/lib/nix-eval-lock.sh with its messages naming `nix`.
# A converging host puts it first on comin's unit path, so comin's
# evaluations never run beside nixbot's, while its builds, which only
# substitute, never wait.
#
# It builds on darwin as well, where no host installs it, so that the
# aarch64-darwin package check evaluates.
{
  lib,
  stdenv,
  writeShellApplication,
  coreutils,
  util-linux,
  procps,
  nixVersions,
  # flake.lib.fleetNix, the Nix every host runs; the rehearsal asserts they
  # agree.
  realNix ? nixVersions.nix_2_35,
  lockFile ? "/etc/nix/eval.lock",
  # flake.lib.nixEvalLockOomScoreAdj, the lock-wrapped nix-eval-jobs's; the
  # rehearsal asserts they agree.
  oomScoreAdj ? 900,
}:
let
  lockScript = builtins.replaceStrings [ "nix-eval-jobs: " ] [ "nix: " ] (
    builtins.readFile ../../../modules/lib/nix-eval-lock.sh
  );
in
writeShellApplication {
  name = "nix";
  runtimeInputs = [
    coreutils
    (lib.getBin util-linux)
  ]
  ++ lib.optional stdenv.hostPlatform.isLinux procps;
  # The subcommand is found by word, not by parsing nix's global options, so
  # an option value placed before it cannot hide an evaluation from the lock.
  text = ''
    lock_file=${lib.escapeShellArg lockFile}
    evaluator=${lib.escapeShellArg (lib.getExe' realNix "nix")}
    oom_score_adj=${toString oomScoreAdj}

    evaluating=0
    previous=
    for arg in "$@"; do
      if [ "$arg" = eval ] || { [ "$previous" = derivation ] && [ "$arg" = show ]; }; then
        evaluating=1
        break
      fi
      previous=$arg
    done
    if [ "$evaluating" = 0 ]; then
      exec "$evaluator" "$@"
    fi
  ''
  + builtins.readFile ../../../modules/lib/lock-holder.sh
  + lockScript;
  passthru = {
    inherit lockFile oomScoreAdj;
    nix = realNix;
  };
  meta = {
    description = "nix that takes the host evaluation lock for nix eval and nix derivation show";
    license = lib.licenses.asl20;
    mainProgram = "nix";
  };
}
