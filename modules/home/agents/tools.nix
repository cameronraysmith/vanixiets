{ ... }:
{
  flake.modules.homeManager.agents =
    {
      pkgs,
      ...
    }:
    let
      antigravity-cli = pkgs.llm-agents.antigravity-cli;
      cursor-agent = pkgs.llm-agents.cursor-agent;
      droid = pkgs.llm-agents.droid;
    in
    {
      # backlog-md is absent: its build failed in auto-patchelf (2025-11)
      home.packages = with pkgs; [
        claude-monitor
        apm
        cursor-agent
        droid
        antigravity-cli
        golem-binary
        hindsight
        ouroboros
      ];
    };
}
