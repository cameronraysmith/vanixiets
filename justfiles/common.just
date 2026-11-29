nix_cmd := "nix --accept-flake-config"
# For recipes whose result a cluster or a gate consumes: nix-stock where `nix` may be iets'
# classic mode (modules/lib/nix-classic.nix), nix elsewhere.
nix_stock := `command -v nix-stock || echo nix` + " --accept-flake-config"
