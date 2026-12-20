# The gated checks declared `measured = false`, each with its runs from the
# telemetry store and the file and line of its entry: the table behind
# fleet-alert's weekly ChecksReadyToClassify post. It evaluates the working
# copy's flake with the caller's Nix and reads the store through obs-query,
# so like obs-query it needs the caller's own ssh to magnetite.
{ ... }:
{
  perSystem =
    {
      pkgs,
      lib,
      self',
      ...
    }:
    {
      apps.classify-ready = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "classify-ready";
            runtimeInputs = [
              pkgs.jq
              pkgs.gawk
            ];
            runtimeEnv.OBS_QUERY = self'.apps.obs-query.program;
            text = builtins.readFile ./classify-ready.sh;
          }
        );
        meta.description = "List the checks declared measured = false with their runs and the class their median gives";
      };
    };
}
