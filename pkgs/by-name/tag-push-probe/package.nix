{
  lib,
  writers,
  programText ? builtins.readFile ./tag_push_probe.py,
}:
(writers.writePython3Bin "tag-push-probe" { flakeIgnore = [ "E501" ]; } programText).overrideAttrs
  (old: {
    meta = (old.meta or { }) // {
      description = "Write the tags pushed lately to the reported repositories, as Prometheus text";
      license = lib.licenses.asl20;
      mainProgram = "tag-push-probe";
    };
  })
