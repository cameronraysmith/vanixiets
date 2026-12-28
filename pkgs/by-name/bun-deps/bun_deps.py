"""Keep the workspace's bun dependencies within Renovate's version holds.

Run from the repository root. modules/lib/renovate-rules.json is the only source of the
holds: every packageRule carrying allowedVersions, expanded to one row per
matched package name (matchPackageNames and matchDepNames, glob patterns left
intact). Ranges are judged by bun's own semver (Bun.semver), the resolver that
writes bun.lock.
"""

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys

RENOVATE_CONFIG = "modules/lib/renovate-rules.json"
WORKSPACE_PACKAGES = ("package.json", "packages/docs/package.json")
DOCS_PACKAGE = "packages/docs/package.json"
SECTIONS = ("dependencies", "devDependencies", "peerDependencies", "optionalDependencies")
PLAYWRIGHT = ("playwright", "@playwright/test")

SATISFIES_JS = "process.exit(Bun.semver.satisfies(process.argv[1], process.argv[2]) ? 0 : 1)"
HIGHEST_ALLOWED_JS = """
  const versions = JSON.parse(await Bun.stdin.text());
  const range = process.argv[1];
  const allowed = versions.filter((v) => !v.includes("-") && Bun.semver.satisfies(v, range));
  allowed.sort(Bun.semver.order);
  console.log(allowed.at(-1) ?? "");
"""


def err(message):
    print(message, file=sys.stderr, flush=True)


def say(message=""):
    print(message, flush=True)


def run(*command, cwd=None):
    result = subprocess.run(command, cwd=cwd)
    if result.returncode != 0:
        sys.exit(result.returncode)


def capture(*command):
    result = subprocess.run(command, stdout=subprocess.PIPE, text=True)
    if result.returncode != 0:
        sys.exit(result.returncode)
    return result.stdout.rstrip("\n")


def read_json(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def write_json(path, value):
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(json.dumps(value, indent=2, ensure_ascii=False) + "\n")


def tsv_field(value):
    if not isinstance(value, str):
        value = json.dumps(value)
    return (
        value.replace("\\", "\\\\")
        .replace("\t", "\\t")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )


def hold_rows():
    """(pattern, range) per matched name, escaped as TSV fields."""
    rows = []
    for rule in read_json(RENOVATE_CONFIG).get("packageRules", []):
        if "allowedVersions" not in rule:
            continue
        names = (rule.get("matchPackageNames") or []) + (rule.get("matchDepNames") or [])
        for name in names:
            rows.append((tsv_field(name), tsv_field(rule["allowedVersions"])))
    return rows


def holds():
    for pattern, allowed in hold_rows():
        say(f"{pattern}\t{allowed}")
    return 0


def satisfies(version, allowed):
    return subprocess.run(["bun", "-e", SATISFIES_JS, version, allowed]).returncode == 0


def highest_allowed(name, allowed):
    info = subprocess.run(
        ["bun", "info", name, "versions", "--json"],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
    )
    pick = subprocess.run(
        ["bun", "-e", HIGHEST_ALLOWED_JS, allowed],
        input=info.stdout,
        stdout=subprocess.PIPE,
    )
    if pick.returncode != 0:
        sys.exit(pick.returncode)
    if info.returncode != 0:
        sys.exit(info.returncode)
    return pick.stdout.decode().rstrip("\n")


def hold_scan(repin):
    """Verify, or with repin enforce, the holds against every workspace package.json.

    `bun update --latest` has no package-name exclusion (-F/--filter selects
    workspaces, and --latest is rejected beside a version spec), so a bulk bump
    is allowed to overshoot and the held ranges are restored afterwards, before
    the lockfile is reconciled.
    """
    violations = 0
    for pattern, allowed in hold_rows():
        if not pattern:
            continue
        if allowed.startswith("/") or allowed.startswith("!/"):
            err(f"error: {pattern} carries a regex allowedVersions ({allowed}).")
            err("       Renovate honours it; this guard only reads semver ranges.")
            return 1
        for package in WORKSPACE_PACKAGES:
            if not os.path.isfile(package):
                continue
            for section in SECTIONS:
                entries = read_json(package).get(section) or {}
                for name, current in entries.items():
                    if not name or not fnmatch.fnmatchcase(name, pattern):
                        continue
                    version = re.sub(r"^[^0-9]*", "", current, count=1)
                    prefix = re.sub(r"[0-9].*$", "", current, count=1)
                    if not version or satisfies(version, allowed):
                        continue
                    violations += 1
                    err(f"HOLD VIOLATED: {name} {current} in {package} ({section}); Renovate allows {allowed}")
                    if not repin:
                        continue
                    highest = highest_allowed(name, allowed)
                    if not highest:
                        err(f"error: no published {name} version satisfies {allowed}.")
                        return 1
                    document = read_json(package)
                    document[section][name] = f"{prefix}{highest}"
                    write_json(package, document)
                    err(f"  re-pinned {name} to {prefix}{highest} in {package}")
    if violations == 0:
        say("Renovate version holds honoured.")
        return 0
    if repin:
        err(f"Re-pinned {violations} held dependency range(s).")
        return 0
    err(f"ERROR: {violations} Renovate version hold(s) violated.")
    return 1


def check_holds():
    return hold_scan(repin=False)


def repin_holds():
    return hold_scan(repin=True)


def repin_playwright():
    """Pin playwright and @playwright/test to the playwright-web-flake driver version.

    The flake input supplies the browsers, so equal versions make them match by
    construction.
    """
    system = capture("nix", "eval", "--impure", "--raw", "--expr", "builtins.currentSystem")
    version = capture(
        "nix", "eval", "--raw", "--inputs-from", ".",
        f"playwright-web-flake#packages.{system}.playwright-driver.version",
    )
    document = read_json(DOCS_PACKAGE)
    if document.get("devDependencies") is None:
        document["devDependencies"] = {}
    for name in PLAYWRIGHT:
        document["devDependencies"][name] = version
    write_json(DOCS_PACKAGE, document)
    say(f"Re-pinned playwright + @playwright/test to {version} in {DOCS_PACKAGE}")
    return 0


def bump():
    say("Bumping workspace root...")
    run("bun", "update", "--latest")
    say("Bumping packages/docs...")
    run("bun", "update", "--latest", cwd="packages/docs")
    return 0


def update_latest_stable():
    """Bump everything but playwright to latest stable, keeping Renovate's holds.

    Playwright keeps its current pins, since its browsers come from the
    playwright-web-flake input; a dependency Renovate holds back is restored to
    the newest version the hold permits.
    """
    dev = read_json(DOCS_PACKAGE).get("devDependencies") or {}
    playwright_pins = {name: dev.get(name) for name in PLAYWRIGHT}

    say("=== Phase 1: Renovate version holds in force ===")
    holds()

    say("=== Phase 2: Bump all deps to latest stable ===")
    bump()

    say("=== Phase 3: Restore playwright pins ===")
    document = read_json(DOCS_PACKAGE)
    if document.get("devDependencies") is None:
        document["devDependencies"] = {}
    document["devDependencies"].update(playwright_pins)
    write_json(DOCS_PACKAGE, document)

    say("=== Phase 4: Re-pin held deps within Renovate's allowedVersions ===")
    status = repin_holds()
    if status != 0:
        return status

    say("=== Phase 5: Reconcile bun.lock ===")
    run("bun", "install", "--lockfile-only")

    say("=== Phase 6: Regenerate bun.nix ===")
    run("nix", "--accept-flake-config", "run", ".#regenerate-bun-nix")

    say("=== Phase 7: Assert holds survived the reconcile ===")
    status = check_holds()
    if status != 0:
        return status

    say("=== Done ===")
    run("git", "--no-pager", "diff", "--stat", "--", "package.json", DOCS_PACKAGE, "bun.lock", "bun.nix")
    say()
    say("Verify playwright pin preserved:")
    pin = re.compile(r'"(playwright|@playwright/test)":')
    with open(DOCS_PACKAGE, encoding="utf-8") as handle:
        lines = [line.rstrip("\n") for line in handle if pin.search(line)]
    if not lines:
        return 1
    for line in lines:
        say(line)
    return 0


COMMANDS = {
    "holds": (holds, "print Renovate's holds, one name<TAB>range row per matched package"),
    "check-holds": (check_holds, "exit 1 after listing every workspace range that breaks a hold"),
    "repin-holds": (repin_holds, "re-pin each range that breaks a hold to the highest published version it allows"),
    "repin-playwright": (repin_playwright, "pin playwright and @playwright/test to the playwright-web-flake driver version"),
    "bump": (bump, "bump every dependency in every workspace to latest stable"),
    "update-latest-stable": (update_latest_stable, "bump all but playwright, restore holds, reconcile bun.lock, regenerate bun.nix"),
}


def main():
    parser = argparse.ArgumentParser(prog="bun-deps", description=__doc__.splitlines()[0])
    subcommands = parser.add_subparsers(dest="command", required=True)
    for name, (_, summary) in COMMANDS.items():
        subcommands.add_parser(name, help=summary)
    arguments = parser.parse_args()
    return COMMANDS[arguments.command][0]()


if __name__ == "__main__":
    sys.exit(main())
