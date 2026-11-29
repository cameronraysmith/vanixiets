set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list docs

# Install workspace dependencies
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

# Format documentation code with Biome
[working-directory('packages/docs')]
format:
    bun run format

# Lint documentation code with Biome
[working-directory('packages/docs')]
lint:
    bun run lint

# Check and fix documentation code with Biome
[working-directory('packages/docs')]
check:
    bun run check:fix

# Validate internal and external links in documentation
linkcheck:
    nix build --accept-flake-config .#checks.$(nix eval --raw --impure --expr builtins.currentSystem).package-vanixiets-docs-test-linkcheck

# Compile all typst and fleet-topology D2 diagrams to SVG and optimize for web
diagrams-build:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Compiling typst diagrams to SVG..."
    cd packages/docs/diagrams
    for typ in *.typ; do
      [ -f "$typ" ] || continue
      name="${typ%.typ}"
      echo "  $typ -> $name.svg"
      typst compile --format svg "$typ" "../public/diagrams/$name.svg"
    done
    echo "Rendering fleet topology views with d2..."
    for view in fleet network; do
      echo "  topology/$view.d2 -> topology-$view.svg"
      d2 --layout elk "topology/$view.d2" "../public/diagrams/topology-$view.svg"
    done
    echo "Optimizing SVGs with svgo..."
    cd ..
    for svg in public/diagrams/*.svg; do
      [ -f "$svg" ] || continue
      echo "  Optimizing $(basename "$svg")"
      svgo --quiet "$svg" -o "$svg"
    done
    echo "Done. Diagrams in packages/docs/public/diagrams/"

# Compile a single typst diagram (without optimization)
[working-directory('packages/docs/diagrams')]
diagrams-compile name:
    typst compile --format svg "{{ name }}.typ" "../public/diagrams/{{ name }}.svg"

# Watch typst diagrams for changes and recompile
[working-directory('packages/docs/diagrams')]
diagrams-watch:
    typst watch --format svg reading-paths.typ ../public/diagrams/reading-paths.svg

[doc('Regenerate the committed fleet map (packages/docs/diagrams/topology/) from flake.lib.fleetTopology; fleet-topology-fresh fails until a placement change has run this')]
topology-generate:
    #!/usr/bin/env bash
    set -euo pipefail
    dir=packages/docs/diagrams/topology
    mkdir -p "$dir"
    for name in fleet.json fleet.d2 network.d2 fleet-table.md; do
      nix eval --raw ".#lib.fleetTopology.files.\"$name\"" > "$dir/$name"
      echo "  $dir/$name"
    done

[doc('Regenerate the committed recipe reference, packages/docs/src/content/docs/reference/justfile-recipes.md, from just --dump with the justfile-reference app as of origin/main; justfile-reference-fresh fails until it is committed')]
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
    sops exec-env secrets/shared.yaml \
      "nix run --accept-flake-config .#deploy-docs -- deployments --limit {{ limit }}"

# Tail live logs from the infra-docs Worker
tail:
    sops exec-env secrets/shared.yaml \
      "nix run --accept-flake-config .#deploy-docs -- tail"

# List the most recent Cloudflare versions of infra-docs
versions limit="10":
    sops exec-env secrets/shared.yaml \
      "nix run --accept-flake-config .#deploy-docs -- versions --limit {{ limit }}"
