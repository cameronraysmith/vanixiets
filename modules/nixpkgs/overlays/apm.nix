{ ... }:
{
  nixpkgsOverlaysByName.apm = [
    (final: _prev: {
      inherit (final.llm-agents) apm;
    })
  ];
}
