"""cases.py PROGRAM: `renovate-preview run` with a stand-in renovate.

The stand-in does what Renovate does with a token for git: it puts the URL that
holds it into the environment of a git child as `url.<url>.insteadOf`, when it got
the token as GITHUB_COM_TOKEN, RENOVATE_TOKEN or in a host rule that is not for one
lookup. The stand-in git writes such a URL into its child's arguments, as git does.
"""

import json
import os
import subprocess
import sys
import tempfile

PLANTED = "planted-by-the-check"
READ_ONLY = f"github_pat_{PLANTED}"

RENOVATE = """
import json, os, subprocess
rules = json.loads(os.environ.get("RENOVATE_HOST_RULES", "[]"))
tokens = [os.environ[n] for n in ("GITHUB_COM_TOKEN", "RENOVATE_TOKEN") if n in os.environ]
tokens += [r["token"] for r in rules if r.get("hostType", "github") == "github"]
child = {n: os.environ[n] for n in ("PATH", "HOME") if n in os.environ}
child |= json.loads(os.environ.get("RENOVATE_CUSTOM_ENV_VARIABLES", "{}"))
if tokens:
    child["REWRITE"] = f"https://x-access-token:{tokens[0]}@github.com/"
with open(RECORD + "/renovate.json", "w") as f:
    json.dump({"env": dict(os.environ), "home": os.listdir(os.environ["HOME"])}, f)
subprocess.run(["git", "ls-remote", "https://github.com/a/b"], env=child, check=True)
deps = [{"depName": "seen", "currentValue": "1", "updates": []}]
if not rules:
    deps.append({"depName": "tag", "skipReason": "github-token-required"})
print(json.dumps({"msg": "packageFiles with updates", "config": {"nix": [{"deps": deps}]}}))
"""

GIT = """
import json, os, sys
argv = ["git-remote-https", sys.argv[-1].replace("https://github.com/", os.environ.get("REWRITE", "https://github.com/"))]
with open(RECORD + "/git.json", "w") as f:
    json.dump({"argv": sys.argv[1:] + argv, "env": dict(os.environ)}, f)
"""


def run(program, *arguments, token=None, mode=0o600, **environment):
    """The program's result, what renovate and git recorded, and the caller's directory."""
    work = tempfile.mkdtemp()
    os.mkdir(f"{work}/bin")
    # The caller is logged in; a program that asks for it gets this token.
    gh = f"print('gho_{PLANTED}')"
    for name, body in (("renovate", RENOVATE), ("git", GIT), ("gh", gh)):
        with open(f"{work}/{name}.py", "w") as f:
            f.write(f"RECORD = {work!r}\n{body}")
        with open(f"{work}/bin/{name}", "w") as f:
            f.write(f'#!/bin/sh\nexec {sys.executable} {work}/{name}.py "$@"\n')
        os.chmod(f"{work}/bin/{name}", 0o755)
    if token is not None:
        with open(f"{work}/token", "w") as f:
            f.write(token + "\n")
        os.chmod(f"{work}/token", mode)
        arguments = (*arguments, "--token-file", f"{work}/token")
    result = subprocess.run(
        [sys.executable, program, "run", *arguments],
        cwd=work, capture_output=True, text=True, check=False,
        env={"PATH": f"{work}/bin:{os.environ['PATH']}", "HOME": work} | environment,
    )

    def record(name):
        try:
            with open(f"{work}/{name}.json") as f:
                return json.load(f)
        except FileNotFoundError:
            return None

    return result, record("renovate"), record("git")


def clean(result, git):
    assert result.returncode == 0, result.stderr
    assert PLANTED not in " ".join(git["argv"]), "a token is in the arguments of a child"
    assert PLANTED not in json.dumps(git["env"]), "a token is in git's environment"
    assert PLANTED not in result.stdout + result.stderr, "a token is printed"
    for name, value in (("GIT_CONFIG_NOSYSTEM", "1"), ("GIT_CONFIG_GLOBAL", "/dev/null"), ("GIT_TERMINAL_PROMPT", "0")):
        assert git["env"].get(name) == value, f"git runs without {name}={value}"


def no_login(program):
    """The caller's own tokens reach neither Renovate nor git; the recipe names an empty file."""
    names = ("GITHUB_TOKEN", "GH_TOKEN", "GITHUB_COM_TOKEN", "RENOVATE_TOKEN", "NPM_TOKEN")
    result, renovate, git = run(program, "--token-file", "", **{name: f"gho_{PLANTED}" for name in names})
    clean(result, git)
    assert PLANTED not in json.dumps(renovate["env"]), "renovate got a token"
    assert renovate["home"] == [], "renovate's HOME is not empty"
    assert "1 more were not looked up" in result.stdout, result.stdout


def read_only_token(program):
    """A read-only token reaches Renovate for its lookups, and no child."""
    result, renovate, git = run(program, token=READ_ONLY)
    clean(result, git)
    rules = json.loads(renovate["env"]["RENOVATE_HOST_RULES"])
    assert {r["hostType"] for r in rules} >= {"github-tags", "github-releases"}, rules
    assert all(r["token"] == READ_ONLY and r["matchHost"] == "https://api.github.com/" for r in rules), rules
    assert renovate["env"]["RENOVATE_GITHUB_TOKEN_WARN"] == "false"
    assert "not looked up" not in result.stdout, result.stdout


def other_kinds(program):
    """A token that can write, a readable file and a missing one stop it."""
    for wanted, arguments in (
        ("fine-grained", {"token": f"gho_{PLANTED}"}),
        ("fine-grained", {"token": ""}),
        ("other accounts", {"token": READ_ONLY, "mode": 0o644}),
    ):
        result, renovate, _ = run(program, **arguments)
        assert result.returncode == 1 and wanted in result.stderr, result.stderr
        assert renovate is None, "renovate was started"
        assert PLANTED not in result.stderr, "a token is printed"
    result, renovate, _ = run(program, "--token-file", "absent")
    assert result.returncode == 1 and renovate is None, result.stderr


def writes_nowhere(program):
    """Every run is on the local platform; the real repository cannot be named."""
    result, renovate, _ = run(program, "false")
    assert result.returncode == 2 and renovate is None, result.stderr


CASES = [no_login, read_only_token, other_kinds, writes_nowhere]

MUTANTS = [
    (no_login, "env=settings,", "env=os.environ | settings,"),
    (no_login, '"HOME": home,', '"HOME": os.environ["HOME"],'),
    (no_login, "json.dumps(GIT_ALONE)", '"{}"'),
    (read_only_token, 'result["RENOVATE_HOST_RULES"] =', 'result["GITHUB_COM_TOKEN"] = token\n        result["RENOVATE_HOST_RULES"] ='),
    (read_only_token, '"hostType": lookup', '"hostType": "github"'),
    (other_kinds, "if not token.startswith(READ_ONLY_KIND) or", "if"),
    (other_kinds, "if shared:", "if False:"),
]


def main():
    program = os.path.abspath(sys.argv[1])
    for case in CASES:
        case(program)
        print(f"ok {case.__name__}")
    with open(program) as f:
        source = f.read()
    for case, rule, without in MUTANTS:
        assert source.count(rule) == 1, f"{rule!r} is not in the program exactly once"
        with tempfile.NamedTemporaryFile("w", suffix=".py") as mutant:
            mutant.write(source.replace(rule, without))
            mutant.flush()
            try:
                case(mutant.name)
            except AssertionError as e:
                print(f"ok {case.__name__} fails without {rule!r}: {str(e)[:70]}")
            else:
                sys.exit(f"{case.__name__} passes without {rule!r}")


if __name__ == "__main__":
    main()
