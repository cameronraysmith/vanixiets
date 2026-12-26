{
  lib,
  writers,
  programText ? builtins.readFile ./queue_bypass_probe.py,
}:
(writers.writePython3Bin "queue-bypass-probe" { flakeIgnore = [ "E501" ]; } programText)
.overrideAttrs
  (old: {
    meta = (old.meta or { }) // {
      description = "Write the last push to a served repository's main that the merge queue did not make, as Prometheus text";
      license = lib.licenses.mit;
      mainProgram = "queue-bypass-probe";
    };
  })
