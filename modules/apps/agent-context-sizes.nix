# nix run .#agent-context-sizes: the size of each composed agent context file
# against its budget, from flake.lib.agentContext and the fragments of the
# flake it is run from, evaluating no home.
{ config, ... }:
let
  inherit (config.flake.lib) agentContext;
in
{
  perSystem =
    {
      pkgs,
      lib,
      config,
      ...
    }:
    {
      apps.agent-context-sizes = {
        type = "app";
        program = lib.getExe (
          pkgs.writeShellApplication {
            name = "agent-context-sizes";
            runtimeInputs = [ config.packages.agent-context-sizes ];
            text = ''
              exec agent-context-sizes \
                ${pkgs.writeText "agent-context.json" (builtins.toJSON agentContext)} \
                ${
                  lib.fileset.toSource {
                    root = ../..;
                    fileset = lib.fileset.unions (
                      [ ../../apm.yml ]
                      ++ map (package: ../home/ai/plugins + "/${package}/.apm/instructions") (
                        lib.attrValues agentContext.packages
                      )
                    );
                  }
                } \
                ${pkgs.apm.version}
            '';
          }
        );
        meta.description = "Print the size of each composed agent context file against its budget";
      };
    };
}
