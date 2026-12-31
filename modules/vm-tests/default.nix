# perSystem.vmTests, transposed to the flake output vmTests.<system>: the
# on-demand runtime tests, outside the pull-request checks output.
#
# Every test is extended with the NixOS test framework's globalTimeout set to
# the limit of the size class its module declares in testSizes.vmTests
# (modules/checks/test-sizes.nix). The driver starts that timer just before
# the test script and, when it fires, releases every VM and container and
# fails the build; the driver and node builds are outside it. A test with no
# testSizes entry fails evaluation, naming it. The mapping keeps the key set
# static: only a test's value reads its entry.
#
# A test that turns off the script's lint or type check, or turns on the
# debug hook or the SSH backdoor, fails evaluation, naming the option. Those
# settings are for a run at a desk, and a committed test keeps its script
# checked and its build free of a hook that waits for a debugger.
# flake.lib.vmTestForbiddenOptions lists the options a test sets of those;
# checks.x86_64-linux.vm-test-forbidden-options shows each one named.
#
# So does a test whose script pipes into `grep -q`, `grep -m` or `head`. These
# leave before their input ends, and the driver runs each command under
# pipefail. In a container a long journal then ends the pipe with 141 although
# the text is there: `succeed` fails and `fail` passes. A QEMU machine's shell
# ignores SIGPIPE, and there it depends on the program. `grep TEXT >/dev/null` and `sed -n 1p` read to the end.
# The rule searches for the usual spellings and proves nothing: `|grep -q`
# without a space passes, and so does `| grep -s -q`.
#
# On a Mac the driver runs as an ordinary program. nix-daemon is a Background
# job there with low-priority I/O, which every process of a build inherits.
# While other programs keep all processors busy, a machine therefore stands still
# for seconds at a time and the test runs out of time. macOS's class between
# the two, `utility`, starves as well. taskpolicy is the host's own program: on a
# Mac whose builds are closed off from the host, a test fails at that line.
{
  lib,
  flake-parts-lib,
  config,
  ...
}:
let
  inherit (config.flake.lib) testSizeLimits;
  type = lib.types.lazyAttrsOf lib.types.package;
  leavesEarly = [
    "| grep -q"
    "| grep -m"
    "| grep -Eq"
    "| grep -Fq"
    "| grep -iq"
    "| grep -xq"
    "| grep --quiet"
    "| head "
  ];
  forbiddenOptions =
    test:
    map (option: option.name) (
      lib.filter (option: option.set) [
        {
          name = "skipLint";
          set = test.config.skipLint;
        }
        {
          name = "skipTypeCheck";
          set = test.config.skipTypeCheck;
        }
        {
          name = "enableDebugHook";
          set = test.config.enableDebugHook;
        }
        {
          name = "sshBackdoor.enable";
          set = test.config.sshBackdoor.enable;
        }
        {
          name = "a pipe into grep -q, grep -m or head";
          set =
            let
              script = test.config.testScriptString;
            in
            builtins.replaceStrings leavesEarly (map (_: "") leavesEarly) script != script;
        }
      ]
    );
in
{
  options = {
    flake.vmTests = lib.mkOption {
      type = lib.types.attrsWith {
        elemType = type;
        lazy = true;
        placeholder = "system";
      };
      default = { };
      description = "See {option}`perSystem.vmTests` for description and examples.";
    };

    perSystem = flake-parts-lib.mkPerSystemOption (
      {
        config,
        pkgs,
        system,
        ...
      }:
      let
        inherit (pkgs.stdenv.hostPlatform) isDarwin;
        asOrdinaryProgram =
          test:
          test.overrideTestDerivation (old: {
            buildCommand = ''
              /usr/sbin/taskpolicy -a -d important "$BASH" -e ${pkgs.writeText "run-test" old.buildCommand}
            '';
          });
      in
      {
        _file = ./default.nix;
        options.vmTests = lib.mkOption {
          inherit type;
          default = { };
          description = "On-demand VM tests, outside the pull-request checks output.";
          apply = lib.mapAttrs (
            name: test:
            let
              entry =
                config.testSizes.vmTests.${name}
                  or (throw "vmTests.${system}.${name} has no testSizes.vmTests entry; declare its size class beside its definition");
              # The options are read from the extended test, the one that is
              # built: reading `test.config` as well would evaluate its machines
              # a second time.
              limited = test.extend {
                modules = [ { globalTimeout = testSizeLimits.${entry.class}; } ];
              };
              forbidden = forbiddenOptions limited;
            in
            lib.throwIf (forbidden != [ ])
              "vmTests.${system}.${name} has ${lib.concatStringsSep ", " forbidden}; a committed test keeps its script linted and type-checked, carries no debug hook or SSH backdoor, and reads a pipe to its end (grep TEXT >/dev/null, sed -n 1p)"
              ((if isDarwin then asOrdinaryProgram else lib.id) limited)
          );
        };
      }
    );
  };

  config.transposition.vmTests = { };
  config.flake.lib.vmTestForbiddenOptions = forbiddenOptions;
}
