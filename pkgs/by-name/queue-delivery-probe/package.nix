{
  lib,
  writeShellApplication,
  coreutils,
}:
writeShellApplication {
  name = "queue-delivery-probe";
  runtimeInputs = [ coreutils ];
  text = builtins.readFile ./queue-delivery-probe.sh;
  meta = {
    description = "Write when nginx last answered a webhook delivery with 200, read from its journal, as Prometheus text";
    license = lib.licenses.asl20;
    mainProgram = "queue-delivery-probe";
  };
}
