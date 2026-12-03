# flake.lib.vmTestMutantScript { subtest; failure; } script: the test script
# of a mutant, a variant of a runtime test. It passes only when the first
# exception to leave a subtest leaves the one named `subtest` and its message
# contains `failure`, and prints that exception; a passing script, any other
# failure and the class's globalTimeout each fail it. The mutant is an
# ordinary test, so vm-tests/default.nix bounds it by its own class limit.
# `script` runs through exec, so the driver's type check and lint see only
# this wrapper: code that only a mutant runs belongs in shell commands.
_: {
  flake.lib.vmTestMutantScript =
    { subtest, failure }:
    script: ''
      import contextlib
      from collections.abc import Generator

      left: list[tuple[str, Exception]] = []
      driver_subtest = subtest


      @contextlib.contextmanager
      def subtest(name: str) -> Generator[None]:
          try:
              with driver_subtest(name):
                  yield
          except Exception as e:
              left.append((name, e))
              raise


      try:
          exec(compile(${builtins.toJSON script}, "testScript", "exec"))
      except Exception:
          if not left or left[0][0] != ${builtins.toJSON subtest} or ${builtins.toJSON failure} not in str(left[0][1]):
              raise
          print(f"mutant rejected in: {left[0][0]}: {left[0][1]!r}", flush=True)
      else:
          raise AssertionError("mutant: the script passed; it must fail in: " + ${builtins.toJSON subtest})
    '';
}
