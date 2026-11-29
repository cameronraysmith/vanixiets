set working-directory := '..'

import 'common.just'

[default]
[private]
list:
    @just --list bun

[doc('Regenerate bun.nix from bun.lock with the pinned bun2nix CLI; needs the devshell (bun2nix and treefmt on PATH), else run nix run .#regenerate-bun-nix')]
regenerate-nix:
    bun2nix --lock-file bun.lock --output-file bun.nix
    treefmt bun.nix

# Bulk-bump every dep in every workspace to latest stable (playwright included;
# its pins are restored by the composite flow). Hits the npm registry.
[doc('Bump every dependency in every workspace to latest stable, playwright included; hits the npm registry')]
bump-all:
    #!/usr/bin/env bash
    set -euo pipefail
    echo "Bumping workspace root..."
    bun update --latest
    echo "Bumping packages/docs..."
    (cd packages/docs && bun update --latest)

# Overwrite playwright + @playwright/test in packages/docs/package.json with the
# exact version of the playwright-web-flake flake input, whose browsers then
# match by construction. Remediation for the e2e browser revision check.
[doc('Pin playwright and @playwright/test in packages/docs/package.json to the version of the playwright-web-flake input, so its browsers match; remediation for the e2e browser revision check')]
repin-playwright:
    #!/usr/bin/env bash
    set -euo pipefail
    FLAKE_PW=$(nix eval --raw --inputs-from . "playwright-web-flake#packages.$(nix eval --impure --raw --expr builtins.currentSystem).playwright-driver.version")
    pkg=packages/docs/package.json
    tmp=$(mktemp)
    jq --arg v "$FLAKE_PW" '
      .devDependencies["playwright"] = $v |
      .devDependencies["@playwright/test"] = $v
    ' "$pkg" > "$tmp"
    mv "$tmp" "$pkg"
    echo "Re-pinned playwright + @playwright/test to $FLAKE_PW in $pkg"

# Print Renovate's version holds, derived from .github/renovate.json: every
# packageRule carrying allowedVersions, expanded to one `name<TAB>range` row per
# matched package name (matchPackageNames and matchDepNames, glob patterns left
# intact). .github/renovate.json is the single source of truth and no hold is
# ever restated here, so adding or lifting a rule there changes this output with
# no justfile edit. Prints nothing when no rule carries allowedVersions.
[doc("Print Renovate's version holds from .github/renovate.json, one name<TAB>range row per matched package; prints nothing when no rule carries allowedVersions")]
holds:
    #!/usr/bin/env bash
    set -euo pipefail
    json="$(just bun _json-cmd)"
    "${json}" -r '
      .packageRules[]
      | select(has("allowedVersions"))
      | .allowedVersions as $range
      | ((.matchPackageNames // []) + (.matchDepNames // []))[]
      | [., $range]
      | @tsv
    ' .github/renovate.json

# Enforce (mode=repin) or verify (mode=check) the derived holds against every
# workspace package.json. `bun update --latest` has no package-name exclusion --
# -F/--filter selects workspaces, and `--latest` is rejected outright when
# combined with a version spec -- so the bump cannot be prevented at the source.
# This mirrors how the composite restores the playwright pins:
# let the bulk bump overshoot, then restore the constrained ranges before the
# lockfile is reconciled, so no broken lockfile is ever produced.
[private]
_hold-scan mode:
    #!/usr/bin/env bash
    set -euo pipefail
    json="$(just bun _json-cmd)"
    violations=0
    # Materialised rather than piped: a `done < <(just bun holds)` process
    # substitution swallows a non-zero exit, so a malformed renovate.json would
    # yield an empty hold list and this guard would report success having checked
    # nothing. Redirecting into a file keeps that failure fatal under set -e.
    holds="$(mktemp -t renovate-holds.XXXXXX)"
    just bun holds > "${holds}"
    while IFS=$'\t' read -r pattern range; do
      [ -n "${pattern:-}" ] || continue
      case "${range}" in
        /*|!/*)
          echo "error: ${pattern} carries a regex allowedVersions (${range})." >&2
          echo "       Renovate honours it; this guard only reads semver ranges." >&2
          exit 1
          ;;
      esac
      for pkg in package.json packages/docs/package.json; do
        [ -f "${pkg}" ] || continue
        for section in dependencies devDependencies peerDependencies optionalDependencies; do
          while IFS=$'\t' read -r name current; do
            [ -n "${name:-}" ] || continue
            case "${name}" in
              ${pattern}) ;;
              *) continue ;;
            esac
            version="$(printf '%s' "${current}" | sed 's/^[^0-9]*//')"
            prefix="$(printf '%s' "${current}" | sed 's/[0-9].*$//')"
            [ -n "${version}" ] || continue
            if bun -e 'process.exit(Bun.semver.satisfies(process.argv[1], process.argv[2]) ? 0 : 1)' \
              "${version}" "${range}"; then
              continue
            fi
            violations=$((violations + 1))
            echo "HOLD VIOLATED: ${name} ${current} in ${pkg} (${section}); Renovate allows ${range}" >&2
            [ "{{ mode }}" = "repin" ] || continue
            max="$(bun info "${name}" versions --json 2>/dev/null | bun -e '
              const versions = JSON.parse(await Bun.stdin.text());
              const range = process.argv[1];
              const allowed = versions.filter((v) => !v.includes("-") && Bun.semver.satisfies(v, range));
              allowed.sort(Bun.semver.order);
              console.log(allowed.at(-1) ?? "");
            ' "${range}")"
            if [ -z "${max}" ]; then
              echo "error: no published ${name} version satisfies ${range}." >&2
              exit 1
            fi
            tmp="$(mktemp)"
            "${json}" --arg s "${section}" --arg n "${name}" --arg v "${prefix}${max}" \
              '.[$s][$n] = $v' "${pkg}" > "${tmp}"
            mv "${tmp}" "${pkg}"
            echo "  re-pinned ${name} to ${prefix}${max} in ${pkg}" >&2
          done < <("${json}" -r --arg s "${section}" \
            '(.[$s] // empty) | to_entries[] | [.key, .value] | @tsv' "${pkg}")
        done
      done
    done < "${holds}"
    if [ "${violations}" -eq 0 ]; then
      echo "Renovate version holds honoured."
      exit 0
    fi
    if [ "{{ mode }}" = "repin" ]; then
      echo "Re-pinned ${violations} held dependency range(s)." >&2
      exit 0
    fi
    echo "ERROR: ${violations} Renovate version hold(s) violated." >&2
    exit 1

[doc("Verify every workspace package.json range still satisfies Renovate's holds; read-only, exits 1 after listing each violation")]
check-holds:
    @just bun _hold-scan check

[doc('Re-pin any range that breaks a Renovate hold down to the highest published version the hold allows, preserving the original range operator')]
repin-holds:
    @just bun _hold-scan repin

# Re-resolves any dep whose locked version no longer satisfies its package.json range.
[doc('Reconcile bun.lock with the current package.json files without touching node_modules')]
lockfile-reconcile:
    bun install --lockfile-only

# Preview outdated deps across all workspaces that update-latest-stable
# would bump. Excludes playwright, which moves only with Renovate's playwright
# group because its browsers come from the playwright-web-flake input.
# The "Latest" column maps to what --latest bumps; "Update" to plain bun update.
[doc('Preview the outdated dependencies across all workspaces that update-latest-stable would bump, playwright excluded')]
outdated:
    bun outdated --recursive '!playwright' '!@playwright/test'

# Bump all non-playwright deps to latest stable, then reconcile bun.lock and
# regenerate bun.nix. Playwright keeps its current pins (see outdated), and
# any dependency Renovate holds back via allowedVersions is restored to the
# newest version that hold permits.
[doc('Bump all non-playwright dependencies to latest stable, restore the Renovate holds, reconcile bun.lock and regenerate bun.nix')]
update-latest-stable:
    #!/usr/bin/env bash
    set -euo pipefail

    pkg=packages/docs/package.json
    pw_pins=$(jq -c '.devDependencies | {playwright, "@playwright/test"}' "$pkg")

    echo "=== Phase 1: Renovate version holds in force ==="
    just bun holds

    echo "=== Phase 2: Bump all deps to latest stable ==="
    just bun bump-all

    echo "=== Phase 3: Restore playwright pins ==="
    tmp=$(mktemp)
    jq --argjson pins "$pw_pins" '.devDependencies += $pins' "$pkg" > "$tmp"
    mv "$tmp" "$pkg"

    echo "=== Phase 4: Re-pin held deps within Renovate's allowedVersions ==="
    just bun repin-holds

    echo "=== Phase 5: Reconcile bun.lock ==="
    just bun lockfile-reconcile

    echo "=== Phase 6: Regenerate bun.nix ==="
    just bun regenerate-nix

    echo "=== Phase 7: Assert holds survived the reconcile ==="
    just bun check-holds

    echo "=== Done ==="
    git diff --stat -- package.json packages/docs/package.json bun.lock bun.nix
    echo ""
    echo "Verify playwright pin preserved:"
    grep -E '"(playwright|@playwright/test)":' packages/docs/package.json

# Resolve the JSON processor this repo actually provides. The default devshell
# ships jaq, not jq (modules/devshells/default.nix), so a recipe that hardcodes
# jq only works for operators who happen to carry jq in a user profile. Both
# accept the --arg/-r/@tsv subset used here and round-trip package.json
# byte-identically, so either is a correct backend.
[private]
_json-cmd:
    #!/usr/bin/env bash
    set -euo pipefail
    for candidate in jaq jq; do
      if command -v "${candidate}" >/dev/null 2>&1; then
        echo "${candidate}"
        exit 0
      fi
    done
    echo "error: neither jaq nor jq is on PATH; enter the devshell." >&2
    exit 1
