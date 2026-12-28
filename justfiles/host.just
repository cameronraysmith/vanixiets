set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list host

[doc('Activate darwin configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
darwin hostname *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- darwin "$@"

[doc('Activate NixOS configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
os hostname *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- os "$@"

[doc('Activate home-manager configuration; --main activates a clean clone of origin/main instead of the working copy, and --rev REV a clean clone of the branch, tag, pr/N or commit id REV fetched from origin, refusing a commit not on main unless --unmerged is given and one from before the post-quantum re-encryption of the secrets; nh flags such as --dry (preview), --ask (confirm) and --verbose pass through')]
[positional-arguments]
home username *FLAGS:
    {{ nix_cmd }} run .#vanixiets-activate -- home "$@"

# Upgrade one cask, including a `version :latest` cask such as wezterm@nightly (activation never upgrades)
upgrade-cask cask:
    /opt/homebrew/bin/brew update
    /opt/homebrew/bin/brew upgrade --cask --greedy {{ cask }}

# pkgs/by-name/clan-update-ask holds the program.
# Usage: just host update-ask magnetite
# A Mac with a launchd.user.agents entry activates only while its primary user
# is logged in at its desktop, so update-ask refuses one whose user is not.
# origin/main here selects only the program that fetches main; --from-main runs
# the fetched commit's program, and refuses when the fetch fails.
[doc('Build a clan machine from the main of the source setting as fetched when the command runs, with the program of that commit, diff its closure against the running system, and update it only after a yes, since clan has no confirmation step before activation, unlike nh --ask')]
[positional-arguments]
update-ask host:
    @echo "update-ask: starting the program of this checkout's origin/main $(git rev-parse origin/main), which fetches main. If it refuses with 'takes the host alone', that origin/main is older than --from-main: fetch and run again"
    {{ nix_cmd }} run ".?rev=$(git rev-parse origin/main)#clan-update-ask" -- --from-main "$@"

# pkgs/by-name/fleet-repair holds the program.
# Usage: just host repair cinnabar <commit of this clone>
[doc('Put a commit of this clone on one NixOS server when the forge, the build service or the private network is down: built on the server, reached at its public or ZeroTier address (--address overrides), returned when it is worse than before; it uploads no secret and needs no root key')]
[positional-arguments]
repair host commit *FLAGS:
    {{ nix_stock }} run .#fleet-repair -- "$@"

# pkgs/by-name/test-account-shell holds the program; run it as the test account.
[doc('Start a shell for a test account without the host shell contributions; --report prints what the host still gives it, -c runs one command')]
[positional-arguments]
test-account-shell *ARGS:
    {{ nix_cmd }} run .#test-account-shell -- "$@"

# pkgs/by-name/test-account-reset-gate runs pkgs/by-name/test-account-reset once a clone run passed it; run it as the logged-out test account.
[doc('Reset one application state on a logged-out test account, by flake.testAccountAppResets name')]
test-account-reset-app app:
    {{ nix_cmd }} run .#test-account-reset -- app {{ app }}

# pkgs/by-name/test-account-reset-gate runs pkgs/by-name/test-account-reset once a clone run passed it; run it as the logged-out test account.
[doc('Empty the home of a logged-out test account except its key, and recreate the stock folders')]
test-account-reset-home:
    {{ nix_cmd }} run .#test-account-reset -- home

# pkgs/by-name/darwin-vm-test holds the program; run it on stibnite as its deploy account.
[doc('Run one darwin clone test in a disposable Tart clone; --mutant NAME runs a mutant, --keep keeps a failed clone')]
[positional-arguments]
darwin-vm-test name *FLAGS:
    {{ nix_cmd }} run .#darwin-vm-test -- run "$@"

# pkgs/by-name/darwin-vm-test holds the program. Run it on stibnite as its deploy account, from Terminal.app or over ssh into stibnite.
# The reason for these two ways is its first contact: it runs /usr/bin/ssh, which from an agent's session or another terminal app raises the Local Network prompt that is never answered.
[doc('Make vanixiets-darwin-base, the suspended base darwin clone tests clone; --disk-size GB, --flake PATH')]
[positional-arguments]
darwin-vm-test-bake *FLAGS:
    {{ nix_cmd }} run .#darwin-vm-test -- bake "$@"

# Body lives in modules/apps/bootstrap/bootstrap.{nix,sh}.
[doc('Idempotent post-nix bootstrap: install direnv if missing, report status; for a first-contact nix install use make bootstrap')]
bootstrap *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#bootstrap -- {{ ARGS }}

# Body lives in modules/apps/bootstrap/verify.{nix,sh}.
[doc('Verify host nix, flakes, direnv and flake metadata (mirror of make verify)')]
bootstrap-verify *ARGS:
    {{ nix_cmd }} run --no-warn-dirty .#verify -- {{ ARGS }}
