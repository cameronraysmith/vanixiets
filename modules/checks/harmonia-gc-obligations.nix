# checks.x86_64-linux.harmonia-gc-obligations: the judge of
# flake.lib.harmoniaGcObligations (modules/system/harmonia-gc.nix) accepts a
# NixOS unit bounded by TimeoutStartSec and a darwin job that runs harmonia-gc's
# argv under `timeout` with its output and errors in the one log. Both must have
# the open-file limit. The judge finds exactly one problem in each mutant. The
# NixOS mutants lack TimeoutStartSec or give another duration. The darwin
# mutants lack the timeout wrapper, wrap a different argument list, lack
# StandardOutPath, lack StandardErrorPath, or have a log path elsewhere. On
# each platform one mutant has no file limit and one has a limit below the
# minimum.
#
# Per-host facts are asserted by modules/checks/machines.nix on every
# nixos-<host> and darwin-<host> check, which already evaluates the
# configuration. No host is evaluated here; the fixtures are literals, so the
# check runs on x86_64-linux only.
{ self, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    let
      o = self.lib.harmoniaGcObligations;
      argv = [
        "/h/bin/harmonia-gc"
        "--delete-older-than"
        "7d"
      ];
      darwinOk = {
        ProgramArguments = [
          "/c/bin/timeout"
          o.bound
        ]
        ++ argv;
        StandardOutPath = o.logPath;
        StandardErrorPath = o.logPath;
        SoftResourceLimits.NumberOfFiles = o.openFiles;
      };
      nixosOk = {
        Type = "oneshot";
        TimeoutStartSec = o.bound;
        LimitNOFILE = o.openFiles;
      };
      darwin = service: {
        platform = "darwin";
        inherit service argv;
        problems = 1;
      };
      nixos = service: {
        platform = "nixos";
        inherit service;
        problems = 1;
      };
      cases = {
        nixosAccepted = nixos nixosOk // {
          problems = 0;
        };
        darwinAccepted = darwin darwinOk // {
          problems = 0;
        };
        nixosNoTimeout = nixos (removeAttrs nixosOk [ "TimeoutStartSec" ]);
        nixosOtherDuration = nixos (nixosOk // { TimeoutStartSec = "4h"; });
        nixosNoFileLimit = nixos (removeAttrs nixosOk [ "LimitNOFILE" ]);
        nixosLowFileLimit = nixos (nixosOk // { LimitNOFILE = 1024; });
        darwinNoWrapper = darwin (darwinOk // { ProgramArguments = argv; });
        darwinOtherArgv = darwin (
          darwinOk
          // {
            ProgramArguments = [
              "/c/bin/timeout"
              o.bound
              "/h/bin/harmonia-gc"
              "--delete-older-than"
              "10d"
            ];
          }
        );
        darwinNoStdout = darwin (removeAttrs darwinOk [ "StandardOutPath" ]);
        darwinNoStderr = darwin (removeAttrs darwinOk [ "StandardErrorPath" ]);
        darwinLogElsewhere = darwin (darwinOk // { StandardErrorPath = "/tmp/harmonia-gc.err"; });
        darwinNoFileLimit = darwin (removeAttrs darwinOk [ "SoftResourceLimits" ]);
        darwinLowFileLimit = darwin (darwinOk // { SoftResourceLimits.NumberOfFiles = 256; });
      };
    in
    lib.optionalAttrs (system == "x86_64-linux") {
      testSizes.checks = {
        harmonia-gc-obligations.class = "small";
      };
      checks.harmonia-gc-obligations = self.lib.mkJudgeCheck pkgs {
        name = "harmonia-gc-obligations";
        judge = case: o.problems { inherit (case) platform service argv; };
        cases = lib.mapAttrs (_: case: { argv = null; } // case) cases;
      };
    };
}
