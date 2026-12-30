#!/usr/bin/env bash
# shellcheck shell=bash
# Runs the flake app `k3d-test-coverage`, whose code is in
# modules/apps/cluster/k3d-test-coverage.{nix,sh}. This file only keeps the
# old path `scripts/k3d-test-coverage.sh` working; nothing in the repository
# calls it.
set -euo pipefail
exec nix run --accept-flake-config --no-warn-dirty \
  "$(git rev-parse --show-toplevel 2>/dev/null || echo .)#k3d-test-coverage" \
  -- "$@"
