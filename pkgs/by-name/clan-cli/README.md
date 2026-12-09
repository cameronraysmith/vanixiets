# clan-cli

clan-core's clan command-line tool with this flake's nixpkgs' age in place of the age clan-core bundles from its own nixpkgs, which does not follow this flake's and carries an older age, so clan generates post-quantum keys and writes `mlkem768p256tagv2` stanzas for tagged readers.
It is not nixpkgs' `clan-cli`, which this package shadows in the fleet's package set.
Every place in this repository that takes the clan CLI takes this package; `checks.x86_64-linux.clan-cli-age` holds that and the bundled age, and fails once the age of clan-core's own nixpkgs is no longer older than this flake's, when this override, that check and this README are re-examined.

## clan's own test suite

clan-core's `passthru.tests` are dropped from this package: their offline fixture pins the `narHash` of each input from clan-core's own `flake.lock`, and this flake makes clan-core follow its own `flake-parts`, `disko`, `nix-darwin`, `sops-nix` and `treefmt-nix`, so from this flake every test that evaluates a clan flake fails with a NAR hash mismatch.
`suite.nix` builds `clan-pytest-with-core` from clan-core's own flake at the revision this flake locks, with no input followed, and this flake's nixpkgs' age; `--arg plain true` builds clan-core's unoverridden suite for comparison.
It is not a check, because it needs about 25 minutes on pyrite.

On every pull request that moves the `clan-core` input (branch `update-clan-core` from the scheduled flake-update effect, or by hand), run the suite at the pull request's head commit and post the result on the pull request before it is enqueued; announce the run first, since it holds pyrite for about 25 minutes.
From a checkout on stibnite, with `<rev>` the head commit:

```sh
src=$(nix flake archive --json --to ssh-ng://pyrite.vanixiets.internal "git+file://$PWD?rev=<rev>" | jq -r .path) && ssh pyrite.vanixiets.internal nix-build-locked nix build -L --no-link --print-out-paths --builders "''" --impure -f "$src/pkgs/by-name/clan-cli/suite.nix" --argstr flake "path:$src"
```

A pass prints the suite's output path; the log's last line counts the passed, failed and skipped tests.
A failure is compared with clan-core's own run of the unoverridden suite (`--arg plain true`, or clan's CI log of the same derivation from `cache.clan.lol`), test by test, before anything is pinned or skipped.
