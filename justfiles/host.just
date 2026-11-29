set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list host

# Activate darwin configuration
darwin hostname *FLAGS:
    @if [ -x /opt/homebrew/bin/brew ]; then /opt/homebrew/bin/brew update; fi
    {{ nix_cmd }} run .#darwin -- {{ hostname }} . {{ FLAGS }}

# Activate NixOS configuration
os hostname *FLAGS:
    {{ nix_cmd }} run .#os -- {{ hostname }} . {{ FLAGS }}

# Activate home-manager configuration
home username *FLAGS:
    {{ nix_cmd }} run .#home -- {{ username }} . {{ FLAGS }}

# Upgrade one cask, including a `version :latest` cask such as wezterm@nightly (activation never upgrades)
upgrade-cask cask:
    /opt/homebrew/bin/brew update
    /opt/homebrew/bin/brew upgrade --cask --greedy {{ cask }}

# Build a clan machine from origin/main, diff its closure against the running system, and update it only after
# a yes: clan has no confirmation step before activation, unlike `nh --ask` (pkgs/by-name/clan-update-ask).
# Usage: just host update-ask magnetite [clan machines update flags]
[positional-arguments]
update-ask host *FLAGS:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#clan-update-ask" -- "$@"

# Idempotent post-nix bootstrap: install direnv if missing, report status
# Body lives in modules/apps/bootstrap/bootstrap.{nix,sh}.
# Chicken-and-egg: for first-contact nix install, use `make bootstrap`.
bootstrap *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#bootstrap -- {{ ARGS }}

# Verify host nix/flakes/direnv/flake-metadata (mirror of `make verify`)
# Body lives in modules/apps/bootstrap/verify.{nix,sh}.
bootstrap-verify *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#verify -- {{ ARGS }}
