# agent-context-sizes DATA ROOT APM_VERSION: the size of each composed agent context file
# against its budget, from the fragments. The app of the same name
# (modules/apps/agent-context-sizes.nix) gives it this flake's data and
# fragments.
{
  lib,
  writers,
}:
(writers.writePython3Bin "agent-context-sizes" {
  flakeIgnore = [ "E501" ];
} (builtins.readFile ./agent_context_sizes.py)).overrideAttrs
  {
    meta = {
      description = "Print the size of each composed agent context file against its budget";
      license = lib.licenses.asl20;
      mainProgram = "agent-context-sizes";
    };
  }
