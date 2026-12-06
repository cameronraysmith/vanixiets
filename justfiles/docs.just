set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list docs

[doc('Install workspace dependencies; outside CI this rewrites bun.lock in place when a package.json no longer matches it')]
install:
    bun install {{ if env("CI", "") != "" { "--frozen-lockfile" } else { "" } }}

# Start documentation development server
[working-directory('packages/docs')]
dev:
    bun run dev

# Build the documentation site
[working-directory('packages/docs')]
build: diagrams-build
    bun run build

# Preview the built documentation site
[working-directory('packages/docs')]
preview:
    bun run preview

[doc('Format documentation code with Biome, rewriting files in place; in a checkout shared with other sessions it rewrites their unrouted files too')]
[working-directory('packages/docs')]
format:
    bun run format

[doc('Lint documentation code with Biome; read-only, writes nothing')]
[working-directory('packages/docs')]
lint:
    bun run lint

[doc('Check documentation code with Biome (lint, formatting and import order); read-only, writes nothing')]
[working-directory('packages/docs')]
check:
    bun run check

[doc("Apply Biome's lint, formatting and import-order fixes to documentation code, rewriting files in place; in a checkout shared with other sessions it rewrites their unrouted files too")]
[working-directory('packages/docs')]
check-fix:
    bun run check:fix

# Validate internal and external links in documentation
linkcheck:
    nix build --accept-flake-config .#checks.$(nix eval --raw --impure --expr builtins.currentSystem).package-vanixiets-docs-test-linkcheck

# Compile all typst and fleet-topology D2 diagrams to SVG and optimize for web (pkgs/by-name/docs-diagrams)
diagrams-build:
    {{ nix_cmd }} run .#docs-diagrams -- build

# Compile a single typst diagram (without optimization)
[working-directory('packages/docs/diagrams')]
diagrams-compile name:
    typst compile --format svg "{{ name }}.typ" "../public/diagrams/{{ name }}.svg"

# Watch typst diagrams for changes and recompile
[working-directory('packages/docs/diagrams')]
diagrams-watch:
    typst watch --format svg reading-paths.typ ../public/diagrams/reading-paths.svg

[doc('Regenerate the committed fleet map (packages/docs/diagrams/topology/) from flake.lib.fleetTopology with pkgs/by-name/docs-diagrams, rewriting those files in place; fleet-topology-fresh fails until a placement change has run this')]
topology-generate:
    {{ nix_cmd }} run .#docs-diagrams -- topology

[doc('Regenerate the committed recipe reference, packages/docs/src/content/docs/reference/justfile-recipes.md, from just --dump with the justfile-reference app as of origin/main, rewriting that file in place; justfile-reference-fresh fails until it is committed')]
reference:
    {{ nix_cmd }} run "git+file://$PWD?rev=$(git rev-parse origin/main)#justfile-reference" -- packages/docs/src/content/docs/reference/justfile-recipes.md

[doc('Run all documentation tests; nixbot builds them as checks.<system>.package-vanixiets-docs-test-*')]
[working-directory('packages/docs')]
test:
    bun run test

# Run documentation unit tests
[working-directory('packages/docs')]
test-unit:
    bun run test:unit

# Run documentation E2E tests
[working-directory('packages/docs')]
test-e2e:
    bun run test:e2e

# Open Playwright HTML report from last E2E test run
[working-directory('packages/docs')]
test-e2e-report:
    bunx playwright show-report

# Generate documentation test coverage report
[working-directory('packages/docs')]
test-coverage:
    bun run test:coverage

# Test a workspace package (install, unit tests, coverage, build, e2e)
test-package package:
    cd packages/{{ package }} && bun install && bun run test:unit && bun run test:coverage && bun run build && bun run test:e2e

# The deploy recipes run the deploy-docs program instead of calling wrangler
# directly, so local runs share its single wrangler invocation path, whose
# argv deploy-docs-rehearsal checks against the real pinned wrangler.
# `sops exec-env secrets/shared.yaml '<cmd>'` exports CLOUDFLARE_API_TOKEN and
# CLOUDFLARE_ACCOUNT_ID for deploy-docs, which reads its secrets from the
# environment only; it takes exactly two positional args (file + one shell
# command string), so the nix-run invocation is one arg, with the commit
# resolved beforehand by the recipe's shell.

[doc('Deploy documentation as the Cloudflare Preview <name> (default: the branch) with the deploy-docs app CI runs, credentials from secrets/shared.yaml; CI uploads pull request previews with the deploy-docs-preview effect')]
deploy-preview name=`git branch --show-current`:
    rev="$(git rev-parse HEAD)" && sops exec-env secrets/shared.yaml \
      "nix run --accept-flake-config .#deploy-docs -- preview --rev $rev --name '{{ name }}' --deployed-by $(whoami)"

[doc("Deploy documentation to Cloudflare Workers (production) with the deploy-docs app CI runs, credentials from secrets/shared.yaml; exits 0 without deploying unless HEAD is main's head on GitHub. CI deploys each push to main with the deploy-docs effect")]
deploy-production:
    rev="$(git rev-parse HEAD)" && sops exec-env secrets/shared.yaml \
      "nix run --accept-flake-config .#deploy-docs -- production --rev $rev --deployed-by $(whoami)"

# List the most recent Cloudflare deployments of infra-docs
deployments limit="10":
    sops exec-env secrets/shared.yaml "nix run --accept-flake-config .#deploy-docs -- deployments --limit {{ limit }}"

# Tail live logs from the infra-docs Worker
tail:
    sops exec-env secrets/shared.yaml "nix run --accept-flake-config .#deploy-docs -- tail"

# List the most recent Cloudflare versions of infra-docs
versions limit="10":
    sops exec-env secrets/shared.yaml "nix run --accept-flake-config .#deploy-docs -- versions --limit {{ limit }}"
