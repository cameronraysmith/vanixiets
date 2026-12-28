{ ... }:
{
  nixpkgsOverlaysByName.ntfy-sh = [
    # ntfy 2.39.0 from nixpkgs' own package definition of the release before,
    # with the hashes nixpkgs records for 2.39.0 at
    # 237243f9ec85d7912548d6419127433a1f81afc8. Once nixpkgs carries 2.39.0
    # or later, evaluation stops here and names what to delete.
    (
      _final: prev:
      let
        # renovate: datasource=github-releases depName=binwiederhier/ntfy
        version = "2.39.0";
        nixpkgsVersion = prev.ntfy-sh.version;
      in
      {
        ntfy-sh =
          assert prev.lib.assertMsg (prev.lib.versionOlder nixpkgsVersion version)
            "nixpkgs now carries ntfy-sh ${nixpkgsVersion}: delete modules/nixpkgs/overlays/ntfy-sh.nix and its overlayOrder entry in modules/nixpkgs/compose.nix";
          (prev.ntfy-sh.override {
            buildNpmPackage =
              args:
              prev.buildNpmPackage (
                args // { npmDepsHash = "sha256-qxTU4mJdRKCR/FGuKZfScjygYKybwKsPfnclkEaEJDQ="; }
              );
          }).overrideAttrs
            {
              inherit version;
              src = prev.fetchFromGitHub {
                owner = "binwiederhier";
                repo = "ntfy";
                tag = "v${version}";
                hash = "sha256-o0w5PyozjHTXaG2n1BQEy4UIYXuJm2HFcSPkAGdH8oA=";
              };
              vendorHash = "sha256-hXgXw/db3tMne5qKbu7EHy6r1yMkxY059F1pUbYvvew=";
            };
      }
    )
  ];
}
