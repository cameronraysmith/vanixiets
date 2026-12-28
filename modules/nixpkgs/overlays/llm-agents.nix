# pkgs.llm-agents: the llm-agents input's packages, built on the input's own
# nixpkgs, so every derivation is the one the input publishes and its cache
# serves. The input's `packages` output filters its whole package set by
# platform, which evaluates every package to read any one of them, including
# packages that fetch their sources from GitHub during evaluation. The input's
# overlay builds the same set without the filter, and calling it directly on
# the input's nixpkgs avoids a second pass over a nixpkgs fixpoint. This file is
# the only reader of the input's packages (checks.x86_64-linux.llm-agents-packages).
{ inputs, ... }:
{
  nixpkgsOverlaysByName.llm-agents = [
    (_final: prev: {
      llm-agents =
        (inputs.llm-agents.overlays.shared-nixpkgs
          inputs.llm-agents.inputs.nixpkgs.legacyPackages.${prev.stdenv.hostPlatform.system}
          { }
        ).llm-agents;
    })
  ];
}
