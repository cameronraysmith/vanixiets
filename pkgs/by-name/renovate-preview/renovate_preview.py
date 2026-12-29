"""Preview Renovate's decisions for the working tree in the current directory.

run [--token-file FILE]: runs Renovate on its local platform, which cannot write a
branch, pull request or issue (renovate's lib/modules/platform/local/index.ts), and
prints the summary table of its JSON log. With LOG_LEVEL set, it streams Renovate's
own log instead. The cache is .direnv/renovate under the current directory.

An empty FILE counts as none.

It uses no login of yours. Renovate starts with an empty HOME and with none of your
variables that could name a credential, and its git reads no git configuration and no
credential helper. Without a token GitHub answers no question about tags and releases,
so Renovate looks none of them up; the summary says how many it left out.

The token in FILE must be fine-grained and must be able to read public repositories
only. Its first letters prove the first, and any other kind is refused. Nothing here
proves the second: that is up to whoever makes it. It goes to api.github.com in a
request header. Renovate must not get it as GITHUB_COM_TOKEN: it gives that to git as a
URL, and git writes the URL into the arguments of its own child, which every account on
the machine can read. A rule for each GitHub lookup keeps it from git (lib/util/git/auth.ts).

summary LOG: prints the summary table of a Renovate JSON log.
"""

import argparse
import json
import os
import shutil
import stat
import subprocess
import sys
import tempfile

FINE_GRAINED = "github_pat_"
NO_TOKEN = "github-token-required"
# Renovate's names for its lookups at GitHub's API.
GITHUB_LOOKUPS = ("github-digest", "github-release-attachments", "github-releases", "github-tags")
# All that Renovate gets of the caller's environment.
PASSED_ON = (
    "PATH",
    "TMPDIR",
    "LANG",
    "HTTP_PROXY",
    "HTTPS_PROXY",
    "NO_PROXY",
    "SSL_CERT_FILE",
    "NODE_EXTRA_CA_CERTS",
)
# Renovate drops these on the way to git unless they are its customEnvVariables.
GIT_ALONE = {
    "GIT_CONFIG_NOSYSTEM": "1",
    "GIT_CONFIG_GLOBAL": os.devnull,
    "GIT_TERMINAL_PROMPT": "0",
}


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
    """(manager, depName, currentValue, proposed) of every dependency Renovate did not
    skip, and the number it skipped for want of a token."""
    rows = []
    unasked = 0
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
                            unasked += dep["skipReason"] == NO_TOKEN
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
    return rows, unasked


def table(rows, unasked):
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
    if unasked:
        lines += [f"{unasked} more were not looked up, because GitHub needs a token for them (--token-file)."]
    return "\n".join(lines)


def switched_off(path):
    """Whether the log says that the repository's configuration disables Renovate."""
    with open(path, encoding="utf-8") as log:
        return any('"disabled-by-config"' in line for line in log)


def summary(path):
    rows, unasked = rows_from_log(path)
    if not rows and switched_off(path):
        err("error: this repository's own configuration switches Renovate off, so there is nothing to preview.")
        raise SystemExit(1)
    if not rows:
        err(
            "error: renovate produced no 'packageFiles with updates' record.",
            f"       The run may have failed; inspect {path}.",
        )
        raise SystemExit(1)
    print(table(rows, unasked), flush=True)


def refuse(*lines):
    err(*lines, "       renovate was not started and nothing was written.")
    raise SystemExit(1)


def token_from(path):
    try:
        with open(path, encoding="utf-8") as file:
            shared = os.fstat(file.fileno()).st_mode & (stat.S_IRWXG | stat.S_IRWXO)
            token = file.read().strip()
    except OSError as error:
        refuse(f"error: {path}: {error.strerror}.")
    if shared:
        refuse(f"error: other accounts have access to {path}; chmod 600 it first.")
    if not token.startswith(FINE_GRAINED) or len(token.split()) != 1:
        refuse(
            f"error: {path} does not hold a fine-grained GitHub token ({FINE_GRAINED}...).",
            "       Make one that can only read public repositories, with no further",
            "       permission: https://github.com/settings/personal-access-tokens/new",
            "       The token of 'gh auth login' can write, so it is not taken.",
        )
    return token


def environment(home, cache_dir, token):
    """The whole environment of Renovate."""
    result = {name: os.environ[name] for name in PASSED_ON if name in os.environ}
    result |= GIT_ALONE | {
        "HOME": home,
        "RENOVATE_CACHE_DIR": cache_dir,
        "RENOVATE_CUSTOM_ENV_VARIABLES": json.dumps(GIT_ALONE),
    }
    if token:
        result["RENOVATE_HOST_RULES"] = json.dumps(
            [
                {"hostType": lookup, "matchHost": "https://api.github.com/", "token": token}
                for lookup in GITHUB_LOOKUPS
            ]
        )
        # It looks for a `github` rule alone and would skip the lookups for want of one.
        result["RENOVATE_GITHUB_TOKEN_WARN"] = "false"
    return result


def renovate(settings, stdout=None):
    status = subprocess.run(["renovate", "--platform=local"], env=settings, stdout=stdout, check=False).returncode
    if status != 0:
        raise SystemExit(status)


def run(token_file):
    token = token_from(token_file) if token_file else None
    cache_dir = os.path.join(os.getcwd(), ".direnv", "renovate")
    os.makedirs(cache_dir, exist_ok=True)
    home = tempfile.mkdtemp(prefix="renovate-home.")
    try:
        settings = environment(home, cache_dir, token)
        err(
            "Dry run: renovate --platform=local, which cannot write branches, pull requests or issues.",
            f"GitHub: {'the token in ' + token_file + ', which must be read-only; that is not checked' if token else 'no token, so its tags and releases are not looked up'}.",
            f"Cache: {cache_dir} (gitignored).",
        )
        log_level = os.environ.get("LOG_LEVEL", "")
        if log_level:
            err(f"LOG_LEVEL={log_level} is set: streaming renovate's raw log.")
            renovate(settings | {"LOG_LEVEL": log_level})
            return
        handle, raw = tempfile.mkstemp(prefix="renovate-run.")
        err(f"Raw log: {raw} (re-run with LOG_LEVEL=debug to stream it instead).")
        with os.fdopen(handle, "w") as log:
            renovate(settings | {"LOG_LEVEL": "debug", "LOG_FORMAT": "json"}, stdout=log)
    finally:
        shutil.rmtree(home, ignore_errors=True)
    summary(raw)
    print("Nothing was written to the repository.")


def main():
    parser = argparse.ArgumentParser(prog="renovate-preview", description=__doc__.splitlines()[0])
    commands = parser.add_subparsers(dest="command", required=True)
    run_parser = commands.add_parser("run", help="run renovate on the working tree and print the summary table")
    run_parser.add_argument(
        "--token-file",
        metavar="FILE",
        help="a file with a GitHub token; it must be fine-grained, which is checked, and read-only for public repositories, which is not",
    )
    summary_parser = commands.add_parser("summary", help="print the summary table of a renovate JSON log")
    summary_parser.add_argument("log")
    arguments = parser.parse_args()
    if arguments.command == "run":
        run(arguments.token_file)
    else:
        summary(arguments.log)


if __name__ == "__main__":
    main()
