# nix run .#bun-deps -- <holds|check-holds|repin-holds|repin-playwright|bump|update-latest-stable>
# Run from the repository root; it reads and writes the working copy's
# package.json files, so it runs as .#bun-deps, not pinned to origin/main.
{ ... }:
{
  perSystem =
    { config, lib, ... }:
    {
      apps.bun-deps = {
        type = "app";
        program = lib.getExe config.packages.bun-deps;
        meta.description = "Keep the workspace's bun dependencies within Renovate's version holds";
      };
    };
}
