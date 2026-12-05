# fleet-converge-observations: writes advance-waves' observations from the
# telemetry store. fleet-converge-observations.service on magnetite runs it;
# checks.x86_64-linux.fleet-converge-observations runs it, and mutants built
# from `programText`, against a fixture store.
{
  lib,
  writers,
  programText ? builtins.readFile ./fleet_converge_observations.py,
}:
(writers.writePython3Bin "fleet-converge-observations" {
  flakeIgnore = [ "E501" ];
} programText).overrideAttrs
  {
    meta = {
      description = "Write the wave advancement's observations from the telemetry store";
      license = lib.licenses.mit;
      mainProgram = "fleet-converge-observations";
    };
  }
