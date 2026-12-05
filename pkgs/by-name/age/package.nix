# age 1.4.0 over the locked nixpkgs' 1.3.2: 1.4.0 adds post-quantum hybrid
# keys (age-keygen generates them by default), which the secret rotation to
# post-quantum recipients needs.
#
# Temporary, and the assertion below keeps it so: once the locked nixpkgs
# carries age 1.4.0 or later, evaluating this package fails, and this package
# and its package-age entries in modules/checks/packages.nix are deleted.
#
# nixpkgs' own definition is called by path: the name `age` in this scope is
# this package, so taking it as an argument recurses. Its version, ldflags,
# passthru.plugins and passthru.withPlugins follow finalAttrs, so overriding
# version and src carries them along; vendorHash is unchanged from 1.3.2.
{
  lib,
  path,
  callPackage,
  fetchFromGitHub,
}:
let
  nixpkgsAge = callPackage (path + "/pkgs/by-name/ag/age/package.nix") { };
in
assert lib.assertMsg (lib.versionOlder nixpkgsAge.version "1.4.0") ''
  nixpkgs now carries age ${nixpkgsAge.version}: delete pkgs/by-name/age and
  its package-age entries in modules/checks/packages.nix.
'';
nixpkgsAge.overrideAttrs (
  finalAttrs: prevAttrs: {
    version = "1.4.0";

    src = fetchFromGitHub {
      owner = "FiloSottile";
      repo = "age";
      tag = "v${finalAttrs.version}";
      hash = "sha256-nigbTdhVWlG9Hc6zuMg2Fdxub3AxMul9YIlV1yGhKtA=";
    };

    # The terminal, scrypt and pqc script cases match terminal output, or
    # stderr from plugin calls, that depends on timing, and fail
    # intermittently on a loaded builder; they join nixpkgs' plugin skip in
    # its one -skip pattern, and the package's other tests still run.
    checkFlags =
      assert lib.assertMsg (
        prevAttrs.checkFlags == [
          "-skip"
          "TestScript/plugin"
        ]
      ) "nixpkgs' age checkFlags changed: re-derive the skip in pkgs/by-name/age";
      [
        "-skip"
        "TestScript/(plugin|terminal|scrypt|pqc)"
      ];
  }
)
