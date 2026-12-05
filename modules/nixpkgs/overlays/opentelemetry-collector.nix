{ ... }:
{
  nixpkgsOverlaysByName.opentelemetry-collector = [
    # Holds the collector at 0.155.0, the release the agent-session path is
    # proven at, from nixpkgs' package files for that release in
    # pkgs/opentelemetry-collector. The release gate in
    # modules/checks/otel-collector-config.nix moves together with it: when
    # it moves, delete this file, its overlayOrder entry and that directory.
    # Go 1.27 removed runtime internals that cockroachdb/swiss links to, so
    # 0.155.0 builds with Go 1.26.
    (
      final: prev:
      let
        held = "0.155.0";
        nixpkgsRelease = prev.opentelemetry-collector-releases.otelcol-contrib.version;
        guard =
          value:
          assert prev.lib.assertMsg
            (builtins.elem nixpkgsRelease [
              "0.166.0"
              held
            ])
            "nixpkgs now carries otelcol-contrib ${nixpkgsRelease}, which this hold of ${held} was not checked against: move the release gate in modules/checks/otel-collector-config.nix, or recheck the hold, and delete modules/nixpkgs/overlays/opentelemetry-collector.nix, its overlayOrder entry and pkgs/opentelemetry-collector";
          value;
        builder = final.callPackage ../../../pkgs/opentelemetry-collector/builder.nix {
          buildGoModule = final.buildGo126Module;
        };
        releases = final.callPackage ../../../pkgs/opentelemetry-collector/releases.nix {
          buildGoModule = final.buildGo126Module;
          go = final.go_1_26;
          opentelemetry-collector-builder = builder;
        };
      in
      {
        opentelemetry-collector-builder = guard builder;
        opentelemetry-collector-releases = guard releases;
        opentelemetry-collector = guard releases.otelcol;
        opentelemetry-collector-contrib = guard releases.otelcol-contrib;
      }
    )
  ];
}
