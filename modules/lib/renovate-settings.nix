# The repositories that Renovate serves and its command allowlist, as static
# flake data. The renovate aspect (modules/nixos/renovate.nix) passes both to
# services.renovate.settings. A check of sciexp/orbifold compares the first
# with what each repository says itself in .github/renovate.json, and
# the renovate-allowed-commands check compares every postUpgradeTasks command
# in .github/renovate.json against it without evaluating any host
# configuration. Each allowlist entry is an anchored regex Renovate tests
# against a compiled task command; they use only anchors, literals, an escaped
# dot, bracket classes and `*`, on which JavaScript and Oniguruma (jq's
# `test`) agree. The realize-pin entry admits one package name and one version
# and no shell metacharacter (openspec automate-package-version-bumps, D8).
{ ... }:
{
  flake.lib.renovateSettings = {
    # The token of a run opens these alone. The App sciexp-renovate has to be
    # installed on each.
    repositories = [
      "sciexp/ironstar"
      "sciexp/vanixiets"
    ];
    allowedCommands = [
      "^nix flake lock$"
      "^nix run \\.#regenerate-bun-nix$"
      # sciexp/ironstar's, whose rules a check of sciexp/orbifold compares.
      "^nix run \\.#crate2nix-regen$"
      "^nix run \\.#bun-deps -- repin-playwright$"
      "^bun install --ignore-scripts$"
      "^nix run \\.#realize-pin -- [a-z0-9][a-z0-9-]* [0-9A-Za-z][0-9A-Za-z.+_-]*$"
    ];
  };
}
