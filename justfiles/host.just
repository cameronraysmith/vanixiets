set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list host

[doc('Activate darwin configuration; --main activates a clean clone of origin/main instead of the working copy; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
darwin hostname *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- darwin "$@"

[doc('Activate NixOS configuration; --main activates a clean clone of origin/main instead of the working copy; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
os hostname *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- os "$@"

[doc('Activate home-manager configuration; --main activates a clean clone of origin/main instead of the working copy; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
home username *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- home "$@"

# Upgrade one cask, including a `version :latest` cask such as wezterm@nightly (activation never upgrades)
upgrade-cask cask:
    /opt/homebrew/bin/brew update
    /opt/homebrew/bin/brew upgrade --cask --greedy {{ cask }}

# pkgs/by-name/clan-update-ask holds the program.
# Usage: just host update-ask magnetite [clan machines update flags]
[doc('Build a clan machine from origin/main, diff its closure against the running system, and update it only after a yes, since clan has no confirmation step before activation, unlike nh --ask')]
[positional-arguments]
update-ask host *FLAGS:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#clan-update-ask" -- "$@"

# Body lives in modules/apps/bootstrap/bootstrap.{nix,sh}.
[doc('Idempotent post-nix bootstrap: install direnv if missing, report status; for a first-contact nix install use make bootstrap')]
bootstrap *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#bootstrap -- {{ ARGS }}

# Body lives in modules/apps/bootstrap/verify.{nix,sh}.
[doc('Verify host nix, flakes, direnv and flake metadata (mirror of make verify)')]
bootstrap-verify *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#verify -- {{ ARGS }}
