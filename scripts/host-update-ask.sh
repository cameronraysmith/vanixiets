#!/usr/bin/env bash
# Starts the program that deploys the signed release to one host by hand, for
# `just host update-ask`: scripts/host-update-ask.sh <host>.
#
# It runs origin/main's program with a root key at hand. That origin/main is
# judged in orbifold alone, so a clone whose top holds the flake is refused,
# and so is a directory in no repository. This stands in the checkout and not
# in the program, since it has to come before the program runs.
set -euo pipefail

flake=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
prefix=$(git -C "$flake" rev-parse --show-prefix) || prefix=
if [ -z "$prefix" ]; then
  echo "update-ask: this is a clone of the public repository, whose origin/main has not been checked, and the program from it would run with access to a root key; run it from orbifold's platform/vanixiets; nothing was started" >&2
  exit 1
fi

cd "$flake"
main=$(git rev-parse origin/main)
echo "update-ask: starting the program of this checkout's origin/main $main, which fetches the signed release. If it refuses with 'takes the host alone', that origin/main is older than --from-release and would deploy main: fetch and run again"
exec nix --accept-flake-config run ".?rev=$main#clan-update-ask" -- --from-release "$@"
