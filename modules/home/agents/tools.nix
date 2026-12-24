{ ... }:
{
  flake.modules.homeManager.agents =
    {
      pkgs,
      ...
    }:
    let
      antigravity-cli = pkgs.llm-agents.antigravity-cli;
      droid = pkgs.llm-agents.droid;
    in
    {
      # backlog-md is absent: its build failed in auto-patchelf (2025-11)
      home.packages = with pkgs; [
        claude-monitor
        apm
        droid
        antigravity-cli
        golem-binary
        hindsight
        ouroboros
      ];
    };
}
