"""Preview Renovate's decisions for the repository in the current directory.

run [DRY_RUN]: checks a GitHub credential (`gh auth token`, else GITHUB_TOKEN from
secrets/shared.yaml through sops) against the GitHub API first, since a bad token makes
lookups return no updates rather than fail; then runs Renovate. DRY_RUN "true" (the
default) uses the local platform, which cannot write a branch, pull request or issue
(renovate's lib/modules/platform/local/index.ts), and prints the summary table of its
JSON log. With LOG_LEVEL set, this dry run streams Renovate's own log instead. Any other
DRY_RUN value runs against the real repository after the slug is typed at an interactive
terminal. The cache is .direnv/renovate under the current directory.

summary LOG: prints the summary table of a Renovate JSON log.

The credential is never put on an argument list: curl reads it from stdin, Renovate
from its environment. Renovate deletes a bare GITHUB_TOKEN
(lib/workers/global/config/parse/env.ts), so lookups get GITHUB_COM_TOKEN and the
platform RENOVATE_TOKEN.
"""

import argparse
import json
import os
import subprocess
import sys
import tempfile

REPO = "cameronraysmith/vanixiets"
SECRETS = "secrets/shared.yaml"


def err(*lines):
    for line in lines:
        print(line, file=sys.stderr)


def alternative(*values):
    """jq's `a // b`: the first value that is neither null nor false."""
    for value in values:
        if value is not None and value is not False:
            return value
    return values[-1]


def tsv_field(value):
    """One field as jq's @tsv writes it."""
    if value is None:
        return ""
    if isinstance(value, bool):
        return "true" if value else "false"
    if isinstance(value, (int, float)):
        return json.dumps(value)
    return (
        str(value)
        .replace("\\", "\\\\")
        .replace("\t", "\\t")
        .replace("\n", "\\n")
        .replace("\r", "\\r")
    )


def proposed(updates):
    if not updates:
        return "-"
    return ", ".join(
        f"{alternative(update.get('newValue'), update.get('newDigest'), '?')} "
        f"({alternative(update.get('updateType'), '?')})"
        for update in updates
    )


def rows_from_log(path):
    """(manager, depName, currentValue, proposed) of every dependency Renovate did not skip."""
    rows = []
    with open(path, encoding="utf-8") as log:
        for number, line in enumerate(log, 1):
            if not line.strip():
                continue
            try:
                record = json.loads(line)
            except json.JSONDecodeError as error:
                raise SystemExit(f"error: {path} line {number} is not JSON: {error}")
            if not isinstance(record, dict) or record.get("msg") != "packageFiles with updates":
                continue
            for manager, package_files in record["config"].items():
                for package_file in package_files:
                    for dep in package_file["deps"]:
                        if dep.get("skipReason") is not None:
                            continue
                        rows.append(
                            tuple(
                                tsv_field(field)
                                for field in (
                                    manager,
                                    alternative(dep.get("depName"), dep.get("packageName"), "?"),
                                    alternative(dep.get("currentValue"), dep.get("currentDigest"), "-"),
                                    proposed(dep.get("updates")),
                                )
                            )
                        )
    return rows


def table(rows):
    dep_width = max(len(row[1]) for row in rows)
    current_width = max(len(row[2]) for row in rows)

    def line(dep, current, proposal):
        return f"  {dep.ljust(dep_width)}  {current.ljust(current_width)}  {proposal}"

    lines = ["", "== renovate dry run: dependencies seen and updates proposed =="]
    for manager in dict.fromkeys(row[0] for row in rows):
        lines += ["", f"-- {manager} --", line("depName", "currentValue", "proposed")]
        lines += [line(row[1], row[2], row[3]) for row in rows if row[0] == manager]
    updated = sum(1 for row in rows if row[3] != "-")
    lines += ["", f"{len(rows)} versioned dependencies, {updated} with a proposed update."]
    return "\n".join(lines)


def summary(path):
    rows = rows_from_log(path)
    if not rows:
        err(
            "error: renovate produced no 'packageFiles with updates' record.",
            f"       The run may have failed; inspect {path}.",
        )
        raise SystemExit(1)
    print(table(rows), flush=True)


def output_of(command, stdin=None):
    """A command's stdout without trailing newlines, whatever its exit status; "" if it cannot start."""
    try:
        result = subprocess.run(
            command,
            input=stdin,
            stdout=subprocess.PIPE,
            stderr=None if stdin is not None else subprocess.DEVNULL,
            text=True,
            check=False,
        )
    except FileNotFoundError:
        return ""
    return result.stdout.rstrip("\n")


def credential():
    token = ""
    source = ""
    if subprocess.run(["gh", "auth", "status"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False).returncode == 0:
        token = output_of(["gh", "auth", "token"])
        source = "gh auth token"
    if not token:
        token = output_of(["sops", "exec-env", SECRETS, 'printf %s "${GITHUB_TOKEN:-}"'])
        source = f"GITHUB_TOKEN from {SECRETS}"
    if not token:
        err(
            "error: no GitHub credential available.",
            f"       Tried 'gh auth token', then GITHUB_TOKEN in {SECRETS}.",
            "       Fix either one: run 'gh auth login', or restore sops access --",
            "       sops cannot decrypt the file (no age key on this machine) or the",
            "       key is missing from it; verify with 'just secrets check'.",
            "       renovate was not started and nothing was written.",
        )
        raise SystemExit(1)
    # A rejected credential must fail here, with its status, not as a warning
    # that is easily missed in renovate's JSON output.
    status = output_of(
        [
            "curl",
            "--silent",
            "--show-error",
            "--config",
            "-",
            "--output",
            "/dev/null",
            "--write-out",
            "%{http_code}",
            "https://api.github.com/user",
        ],
        stdin=f'header = "Authorization: Bearer {token}"\n',
    )
    if status != "200":
        err(
            f"error: this credential is rejected by GitHub (HTTP {status or 'none'}).",
            f"       Source: {source}.",
            "       Remedies: run 'gh auth login' to refresh the gh session, or fix",
            f"       GITHUB_TOKEN in {SECRETS} -- its stored value is a gho_",
            "       OAuth App token, which dies when gh re-authenticates or revokes.",
            "       renovate was not started and nothing was written.",
        )
        raise SystemExit(1)
    err(f"Credential: {source}; accepted by GitHub (HTTP 200). Value not shown.")
    return token


def renovate(arguments, environment, stdout=None):
    status = subprocess.run(
        ["renovate", *arguments], env={**os.environ, **environment}, stdout=stdout, check=False
    ).returncode
    if status != 0:
        raise SystemExit(status)


def run(dry_run):
    token = credential()
    cache_dir = os.path.join(os.getcwd(), ".direnv", "renovate")
    os.makedirs(cache_dir, exist_ok=True)
    if dry_run == "true":
        err(
            "Dry run: renovate --platform=local -- lookups only; this platform cannot",
            "create branches, commits, PRs or issues. Token is read authority only.",
            f"Cache: {cache_dir} (gitignored).",
        )
        log_level = os.environ.get("LOG_LEVEL", "")
        if log_level:
            err(f"LOG_LEVEL={log_level} is set: streaming renovate's raw log.")
            renovate(
                ["--platform=local"],
                {"GITHUB_COM_TOKEN": token, "RENOVATE_CACHE_DIR": cache_dir, "LOG_LEVEL": log_level},
            )
            return
        handle, raw = tempfile.mkstemp(prefix="renovate-run.")
        err(f"Raw log: {raw} (re-run with LOG_LEVEL=debug to stream it instead).")
        with os.fdopen(handle, "w") as log:
            renovate(
                ["--platform=local"],
                {
                    "GITHUB_COM_TOKEN": token,
                    "RENOVATE_CACHE_DIR": cache_dir,
                    "LOG_LEVEL": "debug",
                    "LOG_FORMAT": "json",
                },
                stdout=log,
            )
        summary(raw)
        print("Nothing was written to the repository.")
        return
    if not sys.stdin.isatty():
        err(
            "error: a real run requires an interactive terminal for confirmation.",
            "       Refusing to run non-interactively. Nothing was done.",
        )
        raise SystemExit(1)
    err(
        f"REAL RUN against {REPO} as the owner of the credential above.",
        "This PUSHES BRANCHES, opens/updates/closes PULL REQUESTS and edits the",
        "dependency dashboard issue on the real repository. The hosted Renovate",
        "app normally owns this; a local run competes with it.",
    )
    print("Type the repository slug to proceed (anything else aborts): ", end="", file=sys.stderr, flush=True)
    confirmation = sys.stdin.readline()
    if not confirmation:
        raise SystemExit(1)
    if confirmation.strip(" \t\n") != REPO:
        err("Aborted; renovate was not started and nothing was written.")
        raise SystemExit(1)
    renovate(["--platform=github", REPO], {"RENOVATE_TOKEN": token, "RENOVATE_CACHE_DIR": cache_dir})


def main():
    parser = argparse.ArgumentParser(prog="renovate-preview", description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    run_parser = commands.add_parser("run", help="check the credential and run renovate")
    run_parser.add_argument(
        "dry_run",
        nargs="?",
        default="true",
        help='"true" (default): local platform and summary table; anything else: the real repository',
    )
    summary_parser = commands.add_parser("summary", help="print the summary table of a renovate JSON log")
    summary_parser.add_argument("log")
    arguments = parser.parse_args()
    if arguments.command == "run":
        run(arguments.dry_run)
    else:
        summary(arguments.log)


if __name__ == "__main__":
    main()
