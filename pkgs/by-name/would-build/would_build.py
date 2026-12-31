"""would-build: list what a commit would really build.

The rule that tells a package with a build step from a script, an unpacking or
a prebuilt program is classify(); README.md beside this file states it.
"""

import argparse
import collections
import datetime
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

LONG = 60
UNCLEAR = "tool not recognized"
HYDRA_LIMIT = 40
HYDRA_STALE_DAYS = 60
# Nothing here may build: no import from derivation, and no builder to send one to.
NO_BUILDS = ["--option", "allow-import-from-derivation", "false", "--option", "builders", ""]


def note(text):
    print(f"would-build: {text}", file=sys.stderr)


# Classification


TOOLS = [
    ("Rust", r"cargo-build-hook|(^|-)cargo-\d|^rustc-|maturin"),
    ("Go", r"^go-\d"),
    ("Node", r"npm-build-hook|pnpm-(config|build)-hook|yarn-build-hook"),
    ("Python", r"^(pypa|python|setuptools|flit|poetry|hatch)[\w.-]*build-hook"),
    ("Zig", r"^zig-\d|zig-hook"),
    ("Haskell", r"^ghc-\d"),
    ("Lean", r"^lean(4|-toolchain)?-\d"),
    ("C/C++", r"^(cmake|meson|ninja|scons|bison|flex|autoconf|automake|gfortran|swift)[\w-]*-\d|autoreconf-hook|pkg-config-wrapper"),
]
# The same tools called by name or by path, where a shell command can start.
CALL = re.compile(
    r"(?:^|[;|&(`{!]|\b(?:then|do|else|exec|time|env|command)\s)\s*(?:\w+=\S*\s+)*(?:[\w.$/{}-]*/)?"
    r"(?:(?:cargo|go|npm|pnpm|yarn|bun|zig|cabal|stack|lake|swift)\s+(?:run\s+)?(?:build|test|check|install|generate)\b"
    r"|(?:make|ninja|meson|cmake|scons|rustc|ghc|gcc|g\+\+|cc|c\+\+|clang|tsc)(?=[\s;|&)`]|$))",
    re.M,
)
PREBUILT = r"auto-patchelf-hook|install-fonts-hook|catppuccin-build-hook|vim-gen-doc-hook|wheel-unpack-hook"
MOVING = {
    ":", "true", "runHook", "cp", "mv", "ln", "mkdir", "rm", "chmod", "touch",
    "cd", "pushd", "popd", "install", "tar", "unzip", "echo", "export", "patchShebangs",
}  # fmt: skip


def basename(path):
    return re.sub(r"^(/nix/store/)?[0-9a-z]{32}-", "", str(path))


def environment(drv):
    """The attributes of a derivation, with and without structured attributes."""
    env = dict(drv.get("env") or {})
    if "__json" in env:
        env.update(json.loads(env.pop("__json")))
    env.update(drv.get("structuredAttrs") or {})
    if isinstance(env.get("env"), dict):
        env = {**env["env"], **env}
    return env


def on(value):
    return value not in (None, "", False, "0", "false", [], {})


def words(value):
    return value if isinstance(value, list) else str(value or "").split()


def only_moves(phase):
    """Whether a shell phase holds nothing but commands that move files."""
    if "$(" in phase or "`" in phase:
        return False
    phase = re.sub(r"\\\n", " ", phase)
    for command in re.split(r"[\n;|&]", phase):
        first = command.split("#")[0].split()
        if first and first[0] not in MOVING:
            return False
    return True


def classify(drv):
    """(kind, detail): kind is build, tests, script, unpacking or download."""
    if any(o.get("hash") for o in drv["outputs"].values()):
        return "download", ""
    env = environment(drv)
    inputs = [basename(i) for i in words(env.get("nativeBuildInputs"))]
    tool = next((n for n, p in TOOLS if any(re.search(p, i) for i in inputs)), None)
    kind, detail = shape(drv, env, tool, inputs)
    if kind not in ("script", "unpacking"):
        return kind, detail
    # A build tool says more than the shape around it.
    keys = ("buildCommand", "installPhase") if on(env.get("dontBuild")) else ("buildCommand", "buildPhase", "installPhase")
    called = any(CALL.search(str(env.get(k) or "")) for k in keys)
    if tool or called:
        return "build", f"{tool or 'a tool'} in {'a script' if kind == 'script' else 'an unpacking'}"
    return kind, detail


def shape(drv, env, tool, inputs):
    """classify() by how the derivation is written."""
    if any(env.get(k) is not None for k in ("buildCommand", "text")) or env.get("buildCommandPath"):
        return "script", ""
    local = on(env.get("preferLocalBuild"))
    if local and any(on(env.get(k)) for k in ("src", "unpackPhase", "extractPhase")):
        return "unpacking", ""
    if local or not on(env.get("stdenv")):
        return "script", ""
    args = drv.get("args") or []
    if args and not re.search(r"(default-builder|source-stdenv)\.sh$", args[-1]):
        return "script", ""
    phases = words(env.get("phases"))
    if on(env.get("dontBuild")) or (phases and "buildPhase" not in phases):
        if on(env.get("doCheck")) and on(env.get("checkPhase")):
            return "tests", "tests"
        return "unpacking", ""
    if on(env.get("buildPhase")):
        if only_moves(env["buildPhase"]):
            return "unpacking", ""
        return "build", tool or "own build phase"
    if str(env.get("src") or "").endswith(".whl"):
        return "unpacking", ""
    if tool:
        return "build", tool
    if any(on(env.get(k)) for k in ("makeFlags", "buildFlags", "configureFlags")):
        return "build", "make"
    if any(re.search(PREBUILT, i) for i in inputs):
        return "unpacking", ""
    return "build", UNCLEAR


# Names


def name_key(name):
    """A derivation's name without its versions, to find an earlier build."""
    name = re.sub(r"^python3\.\d+-", "python3-", name)
    first, *rest = name.split("-")
    return "-".join([first] + [w for w in rest if w != "unstable" and not re.match(r"\d", w)])


def package_name(drv):
    env = environment(drv)
    pname = env.get("pname") or re.sub(r"-\d.*", "", drv["name"])
    return re.sub(r"^python3\.\d+-", "", pname)


def candidates(drv):
    """The nixpkgs attributes a derivation may come from, best first."""
    name, pname = drv["name"], package_name(drv)
    out = []
    python = re.match(r"python3\.(\d+)-", name)
    if python:
        out.append([f"python3{python[1]}Packages", pname])
    for prefix, group in (
        ("vimplugin-", "vimPlugins"),
        ("tmuxplugin-", "tmuxPlugins"),
        ("typst-package-", "typstPackages"),
        ("nerd-fonts-", "nerd-fonts"),
    ):
        if name.startswith(prefix):
            out.append([group, pname.removeprefix(prefix)])
    out.append([pname])
    version = re.search(r"-(\d+)(?:\.(\d+))?", name)
    if version:
        out.append([f"{pname}_{version[1]}"])
        if version[2]:
            out.append([f"{pname}_{version[1]}_{version[2]}"])
    return out


# Nix


def nix_command():
    return shutil.which("nix-stock") or "nix"


def run(command, what, stdin=None):
    done = subprocess.run(command, input=stdin, capture_output=True, text=True)
    if done.returncode:
        raise RuntimeError(f"{what} failed: {done.stderr.strip()[-1500:]}")
    return done


def evaluate(expression, argument, what):
    """Evaluate a function of one JSON value; import from derivation is refused, since it builds."""
    wait_for_evaluators()
    with tempfile.TemporaryDirectory() as directory:
        for file, text in (("f.nix", expression), ("a.json", json.dumps(argument))):
            with open(os.path.join(directory, file), "w") as handle:
                handle.write(text)
        directory = os.path.realpath(directory)
        call = f"import {directory}/f.nix (builtins.fromJSON (builtins.readFile {directory}/a.json))"
        command = [nix_command(), "eval", "--impure", "--json", *NO_BUILDS, "--expr", call]
        return json.loads(run(command, what).stdout)


FACTS = """
{ ref }:
let
  f = builtins.getFlake ref;
  dir = f.outPath + "/pkgs/by-name";
in
{
  source = f.outPath;
  substituters = (import (f.outPath + "/flake.nix")).nixConfig.extra-substituters or [ ];
  systems = f.lib.gatedSystems or [ builtins.currentSystem ];
  own = if builtins.pathExists dir then builtins.attrNames (builtins.readDir dir) else [ ];
  inputs = builtins.mapAttrs (_: i: i.outPath) f.inputs;
}
"""

NIXPKGS = """
{ ref, system, queries }:
let
  f = builtins.getFlake ref;
  pkgs = import f.inputs.nixpkgs.outPath {
    inherit system;
    overlays = [ ];
    config = {
      allowUnfree = true;
      allowBroken = true;
      allowUnsupportedSystem = true;
      allowInsecurePredicate = _: true;
    };
  };
  try = x: let r = builtins.tryEval x; in if r.success then r.value else null;
  step = set: name: if builtins.isAttrs set then try (set.${name} or null) else null;
  drvOf = path:
    let v = builtins.foldl' step pkgs path;
    in if builtins.isAttrs v then try (v.drvPath or null) else null;
in
builtins.mapAttrs (_: map (path: { inherit path; drv = drvOf path; })) queries
"""

OVERLAY = """
{ ref, system, names }:
let
  f = builtins.getFlake ref;
  pkgs = import f.inputs.nixpkgs.outPath {
    inherit system;
    config.allowUnfree = true;
    overlays = [ f.overlays.default ];
  };
  attrs = removeAttrs (f.overlays.default pkgs pkgs) (builtins.attrNames (f.packages.${system} or { }));
  nameOf = a: let r = builtins.tryEval (attrs.${a}.name or ""); in if r.success then r.value else "";
in
builtins.listToAttrs (
  builtins.filter (p: builtins.elem p.name names) (
    map (a: { name = nameOf a; value = a; }) (builtins.attrNames attrs)
  )
)
"""

INPUTS = """
{ ref, system, names }:
let
  f = builtins.getFlake ref;
  wanted = builtins.listToAttrs (map (name: { inherit name; value = null; }) names);
in
builtins.mapAttrs (
  _: i:
  builtins.mapAttrs (
    _: p: let r = builtins.tryEval (p.name or ""); in if r.success then r.value else ""
  ) (builtins.intersectAttrs wanted (i.packages.${system} or { }))
) (removeAttrs f.inputs [ "nixpkgs" "self" ])
"""


def wait_for_evaluators():
    """A Mac has no evaluation lock: let a running evaluation finish first."""
    if sys.platform != "darwin":
        return
    pattern = r"(^|/)(nix-eval-jobs(-stock)?|iets)( |$)"
    said = 0
    while subprocess.run(["pgrep", "-f", pattern], capture_output=True).returncode == 0:
        if time.monotonic() - said > 30:
            note("waiting for another evaluation on this Mac")
            said = time.monotonic()
        time.sleep(3)


def roots(ref, target):
    """{drvPath: attribute} of a flake attribute or a set of them."""
    wait_for_evaluators()
    command = [
        "nix-eval-jobs", "--flake", f"{ref}#{target}", "--force-recurse", *NO_BUILDS,
        "--option", "eval-cache", "false", "--option", "accept-flake-config", "true",
    ]  # fmt: skip
    done = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
    found = {}
    for line in done.stdout.splitlines():
        job = json.loads(line)
        if job.get("error"):
            note(f"{target}.{job.get('attr')} does not evaluate and is left out: {job['error'].strip()[-300:]}")
        elif "drvPath" in job:
            found[job["drvPath"]] = job.get("attr") or target
    if done.returncode and not found:
        raise RuntimeError(f"evaluating {target} failed: {done.stderr.strip()[-1500:]}")
    if done.returncode:
        note(f"the evaluation of {target} exited {done.returncode}; the list may be incomplete")
    return found


def to_build(text):
    """The derivations `nix build --dry-run` announces as builds."""
    found, building = [], False
    for line in text.splitlines():
        if line.startswith("  "):
            if building and line.strip().endswith(".drv"):
                found.append(line.strip())
        else:
            building = "will be built" in line
    return found


def missing(drvs, substituters):
    """What neither the caches nor this machine's store has."""
    command = [nix_command(), "build", "--dry-run", "--no-link", *NO_BUILDS]
    if substituters:
        command += ["--option", "substituters", " ".join(substituters)]
    done = run([*command, *[f"{d}^*" for d in drvs]], "nix build --dry-run")
    if "don't know how to build" in done.stderr:
        raise RuntimeError(f"nix build --dry-run: {done.stderr.strip()[-1500:]}")
    for line in done.stderr.splitlines():
        if re.match(r"(warning|error):", line) and re.search(r"unable to download|disabl|untrusted", line):
            note(line.strip())
    return to_build(done.stderr)


def show(drvs):
    found, drvs = {}, list(drvs)
    while drvs:
        command = [nix_command(), "derivation", "show", *NO_BUILDS, *drvs[:300]]
        del drvs[:300]
        out = json.loads(run(command, "nix derivation show").stdout)
        for path, drv in out.get("derivations", out).items():
            found[path if path.startswith("/") else f"/nix/store/{path}"] = drv
    return found


def input_drvs(drv):
    paths = drv.get("inputDrvs") or (drv.get("inputs") or {}).get("drvs") or {}
    return [p if p.startswith("/") else f"/nix/store/{p}" for p in paths]


# Times


# nixbot writes an index beside each attribute's log (nixbot/logstore.py). It
# names every derivation that run built. For each one it has the time of the
# first log line and of the end, and the number of lines before the first phase.
# The index stands at the end of its file.
READ_INDEXES = r"""
import json, os, re, sys
since = int(sys.argv[1])
root = "/var/lib/nixbot/logs"
best = {}
numbers = sorted((int(x) for x in os.listdir(root) if x.isdigit()), reverse=True)
for number in numbers:
    if number < since:
        break
    for f in os.scandir(f"{root}/{number}"):
        if not f.name.endswith(".nbl1"):
            continue
        h = os.open(f.path, os.O_RDONLY)
        try:
            size = os.fstat(h).st_size
            tail = os.pread(h, 4096, max(0, size - 4096))
            length = int.from_bytes(tail[-8:-4], "little")
            if tail[-4:] != b"NBL1" or length > size - 8:
                continue
            if length > len(tail) - 8:
                tail = os.pread(h, length + 8, size - length - 8)
        finally:
            os.close(h)
        if b'"built"' not in tail:
            continue
        system = re.search(r"(x86_64|aarch64)-(linux|darwin)", f.name)
        for e in json.loads(tail[-8 - length:-8]):
            key = f"{system[0] if system else ''} {e['name']}"
            if e["status"] != "built" or not e["t0"] or not e["t1"]:
                continue
            before = e["ph"][0][1] if e["ph"] else -1
            runs = best.setdefault((key, before >= 0), [])
            runs.append([e["t1"], e["t1"] - e["t0"], before])
            if len(runs) > 3:
                runs.remove(min(runs))
built = {}
for (key, _), runs in best.items():
    built.setdefault(key, []).extend(sorted(runs))
print(json.dumps({"newest": numbers[0] if numbers else 0, "built": built}))
"""


def nixbot_times():
    """{"<system> <name>": [[end, duration, lines before the first phase or -1]]}, times in ms.

    It holds the last three runs with phases and the last three without. Only runs newer than the last call's are read.
    """
    cache = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "would-build", "nixbot.json")
    known = {"newest": 0, "built": {}}
    if os.path.exists(cache):
        with open(cache) as handle:
            known = json.load(handle)
    # A run numbered lower may still have been building at the last call.
    since = max(0, known["newest"] - 50)
    remote = f'sudo -n -u nixbot nice -n 19 "$(command -v python3)" - {since}'
    command = ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", os.environ["LOG_HOST"], remote]
    try:
        new = json.loads(run(command, "reading nixbot's records", READ_INDEXES).stdout)
    except (RuntimeError, OSError, ValueError) as error:
        note(f"{str(error)[:300]}; build times come from earlier calls only")
        return known["built"]
    known["newest"] = max(known["newest"], new["newest"])
    for key, runs in new["built"].items():
        merged = known["built"].get(key, []) + [r for r in runs if r not in known["built"].get(key, [])]
        known["built"][key] = [r for phased in (True, False) for r in sorted(m for m in merged if (m[2] >= 0) == phased)[-3:]]
    os.makedirs(os.path.dirname(cache), exist_ok=True)
    with open(cache + ".new", "w") as handle:
        json.dump(known, handle)
    os.replace(cache + ".new", cache)
    return known["built"]


Time = collections.namedtuple("Time", "end seconds exact least")


def last_times(nixbot):
    """{(system, name without versions, whether the runs have phases): Time}.

    A first line that comes before the first phase may be the dispatcher's
    "<host>: building ...", after which the build can still wait for a slot. Such
    a run gives only an upper bound. The last exact run counts, or else the
    smallest bound of the last three. least is the shortest of the last three
    runs, None when there are fewer.
    """
    runs = collections.defaultdict(list)
    for key, builds in nixbot.items():
        system, name = key.split(" ", 1)
        for run_ in builds:
            runs[system, name_key(name), run_[2] >= 0].append(run_)
    times = {}
    for key, builds in runs.items():
        last = sorted(builds)[-3:]
        exact = [r for r in last if r[2] == 0]
        end, took, _ = exact[-1] if exact else min(last, key=lambda r: r[1])
        least = min(r[1] for r in last) / 1000 if len(last) == 3 else None
        times[key] = Time(end / 1000, took / 1000, bool(exact), least)
    return times


# Reasons


def nix_files(source, *tops):
    walks = (os.walk(os.path.join(source, top)) for top in tops)
    return [os.path.join(d, f) for walk in walks for d, _, fs in walk for f in fs if f.endswith(".nix")]


def place(source, names):
    """The first file and line under modules/ that overrides or defines one of the names."""
    either = "|".join(re.escape(n) for n in sorted(names))
    override = re.compile(rf"(?<![\w-])(?:{either})\)?\.override|^\s*(?:{either})\s*=.*\b(?:prev|final)\b")
    define = re.compile(rf"^\s*(?:{either})\s*=")
    named = re.compile(rf"\bp?name\s*=\s*\"(?:{either})\"")
    files = nix_files(source, "modules")
    files.sort(key=lambda p: ("/modules/nixpkgs/" not in p, p))
    overlays = [f for f in files if "/modules/nixpkgs/" in f]
    for pattern, where in ((override, overlays), (define, overlays), (override, files), (named, files)):
        for path in where:
            with open(path) as handle:
                for number, line in enumerate(handle, 1):
                    if pattern.search(line):
                        return f"{os.path.relpath(path, source)}:{number}"
    return None


def differences(ours, plain, get, listed):
    """The derivations through which two versions of one package differ, from it down its inputs."""
    chain = [ours]
    while True:
        a, b = collections.defaultdict(set), collections.defaultdict(set)
        for names, path in ((a, ours), (b, plain)):
            for i in input_drvs(get(path)):
                names[basename(i)].add(i)
        differing = [n for n in sorted(a) if n in b and a[n] - b[n] and b[n] - a[n]]
        if not differing:
            return chain
        # A package that is itself missing from the caches explains more than a build tool.
        name = next((n for n in differing if a[n] & listed.keys()), differing[0])
        ours, plain = min(a[name] - b[name]), min(b[name] - a[name])
        chain.append(ours)


def owner(name, names):
    """The longest of names that name equals or extends."""
    return max((n for n in names if name == n or name.startswith(n + "-")), key=len, default=None)


HYDRA_ROW = re.compile(
    r'title="([^"]+)"[^>]*class="build-status".*?/build/(\d+)".*?data-timestamp="(\d+)"|'
    r'title="([^"]+)"[^>]*class="build-status".*?/build/(\d+)"', re.S,
)  # fmt: skip


def hydra_latest(page):
    """(status, build id, end) of the first row of a Hydra job page."""
    row = re.search(r"<tbody>\s*<tr>(.*?)</tr>", page, re.S)
    found = HYDRA_ROW.search(row[1]) if row else None
    if not found:
        return None
    return found[1] or found[4], found[2] or found[5], int(found[3] or 0)


def fetch(url, accept="text/html"):
    request = urllib.request.Request(url, headers={"Accept": accept, "User-Agent": "vanixiets would-build"})
    with urllib.request.urlopen(request, timeout=30) as answer:
        return answer.read().decode()


def day(seconds):
    return datetime.datetime.fromtimestamp(seconds, datetime.timezone.utc).strftime("%Y-%m-%d")


def hydra_reason(attribute, system, drv_path, get=fetch, now=None):
    try:
        latest = hydra_latest(get(f"https://hydra.nixos.org/job/nixpkgs/trunk/{attribute}.{system}"))
        if not latest:
            return "Hydra has no finished build"
        status, number, end = latest
        if end and (now or time.time()) - end > HYDRA_STALE_DAYS * 86400:
            return f"not built at Hydra any more, last {day(end)}"
        build = json.loads(get(f"https://hydra.nixos.org/build/{number}", "application/json"))
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return "not built at Hydra at all"
        return f"Hydra answered {error.code}"
    except (OSError, ValueError) as error:
        return f"Hydra not reached ({error})"
    same = build.get("drvpath") == drv_path
    if status == "Succeeded":
        return f"built at Hydra {day(end)}, not in the cache" if same else f"not built at Hydra yet, last good {day(end)}"
    if same:
        return f"{status.lower()} at Hydra {day(end)}, build {number}"
    return f"not built at Hydra yet; {status.lower()} there {day(end)} at another revision, build {number}"


def reasons(ref, facts, listed, all_drvs, root_names, ask_hydra):
    """{drvPath: why no cache has it}."""
    why, unchanged, seen = {}, {}, dict(all_drvs)

    def shown(path):
        if path not in seen:
            seen.update(show([path]))
        return seen[path]

    stems = {
        os.path.basename(f).removesuffix(".nix"): os.path.relpath(f, facts["source"])
        for f in nix_files(facts["source"], "modules/checks", "pkgs")
        if os.path.basename(f) not in ("default.nix", "package.nix")
    }
    by_system = collections.defaultdict(dict)
    for path, drv in listed.items():
        by_system[drv["system"]][path] = drv
    for system, drvs in by_system.items():
        plain, theirs = {}, {}
        queries = {p: candidates(d) for p, d in drvs.items()}
        names = sorted({package_name(d) for d in drvs.values()})
        full = sorted({d["name"] for d in drvs.values()})
        answers = []
        for expression, argument, what in (
            (NIXPKGS, {"queries": queries}, "nixpkgs' own packages"),
            (OVERLAY, {"names": full}, "the overlays' packages"),
            (INPUTS, {"names": names}, "the inputs' packages"),
        ):
            try:
                answers.append(evaluate(expression, {"ref": ref, "system": system, **argument}, f"evaluating {what}"))
            except RuntimeError as error:
                note(f"{error}\nthe reasons for {system} are incomplete, because they do not use {what}")
                answers.append({})
        plain, overlaid, theirs = answers
        for path, drv in drvs.items():
            name = package_name(drv)
            found = [c for c in plain.get(path, []) if c["drv"]]
            same = next((c for c in found if c["drv"] == path), None)
            if same:
                unchanged[path] = ".".join(same["path"])
                continue
            mine = owner(name, facts["own"]) or owner(name, ["vanixiets"])
            if mine:
                why[path] = f"ours: pkgs/by-name/{mine}" if mine != "vanixiets" else "ours"
                continue
            if path in root_names:
                why[path] = f"ours: {root_names[path]}"
                continue
            source = str(environment(drv).get("src") or "")
            by = next((i for i, p in facts["inputs"].items() if i != "nixpkgs" and source.startswith(p)), None)
            by = by or next((i for i, n in theirs.items() if n.get(name) == drv["name"]), None)
            by = by or owner(name, facts["inputs"])
            if by:
                why[path] = f"third-party input: {by}"
                continue
            if drv["name"] in overlaid:
                attribute = overlaid[drv["name"]]
                why[path] = f"changed by us: {place(facts['source'], {attribute}) or 'overlay of ' + attribute}"
                continue
            if not found:
                file = owner(name, stems)
                where = place(facts["source"], {name}) or (file and stems[file])
                why[path] = f"ours: {where}" if where else "origin not found"
                continue
            near = next((c for c in found if basename(c["drv"]) == basename(path)), found[0])
            chain = [path]
            if basename(near["drv"]) == basename(path):
                chain = differences(path, near["drv"], shown, listed)
            why[path] = f"differs from nixpkgs' {'.'.join(near['path'])}"
            # The package's own override first, then the deepest difference up.
            for at in [path, *reversed(chain[1:])]:
                names = {package_name(shown(at))} | ({near["path"][-1]} if at == path else set())
                where = place(facts["source"], names)
                if where:
                    why[path] = f"changed by us: {where}" + ("" if at == path else f", through {shown(at)['name']}")
                    break
            else:
                if len(chain) > 1:
                    why[path] += f", through {shown(chain[-1])['name']}"
                elif basename(near["drv"]) != basename(path):
                    why[path] += f", which is {basename(near['drv']).removesuffix('.drv')}"
                else:
                    why[path] += ", override not found in modules/"
    for count, (path, attribute) in enumerate(unchanged.items()):
        if not ask_hydra:
            why[path] = "nixpkgs, unchanged; Hydra not asked"
        elif count >= HYDRA_LIMIT:
            why[path] = f"nixpkgs, unchanged; Hydra not asked, more than {HYDRA_LIMIT}"
        else:
            why[path] = f"nixpkgs, unchanged: {hydra_reason(attribute, listed[path]['system'], path)}"
            time.sleep(0.5)
    return why


# Output


def duration(seconds):
    seconds = round(seconds)
    if seconds < 60:
        return f"{seconds}s"
    if seconds < 3600:
        return f"{seconds // 60}m{seconds % 60:02}s"
    return f"{seconds // 3600}h{seconds % 3600 // 60:02}m"


PLURAL = {"quick": "builds under a minute", "script": "scripts, texts and links", "unpacking": "unpackings and prebuilt programs", "download": "downloads"}


def select(drvs, times):
    """([(drvPath, detail, time)] longest first, {kind: number left out})."""
    rows, rest = [], collections.Counter()
    for path, drv in drvs.items():
        kind, detail = classify(drv)
        key = drv["system"], name_key(drv["name"])
        # A package's run without phases built nothing: it waited for another build or fetched.
        took = times.get((*key, True))
        inside = " in a" in detail
        if not took and (kind == "script" or inside):
            took = times.get((*key, False))
        if (detail == UNCLEAR or inside) and took and took.seconds < LONG:
            rest["quick"] += 1
        elif kind in ("build", "tests"):
            rows.append((path, detail, took))
        elif kind != "download" and took and (took.least or 0) >= LONG:
            # The shortest run, since one run of a script on a busy machine can take minutes.
            rows.append((path, f"long {kind}", took))
        else:
            rest[kind] += 1
    rows.sort(key=lambda r: (-(r[2].seconds if r[2] else -1), drvs[r[0]]["name"]))
    return rows, rest


def last_line(rows, rest):
    known = [r[2].seconds for r in rows if r[2]]
    parts = ", ".join(f"{rest[k]:,} {PLURAL[k]}" for k in PLURAL if rest[k])
    left = f"{sum(rest.values()):,} not listed" + (f" ({parts})" if parts else "")
    return f"{len(rows)} listed, {left}; the {len(known)} known times add up to at most {duration(sum(known))}"


def table(rows, drvs, why):
    counts = collections.Counter()
    for path, detail, took in rows:
        shown = f"{'' if took.exact else '<='}{duration(took.seconds)} {day(took.end)}" if took else "not known"
        name = drvs[path]["name"]
        name = name if len(name) <= 60 else name[:59] + "…"
        counts[name, drvs[path]["system"], shown, detail, why.get(path, "not asked")] += 1
    cells = [("NAME", "SYSTEM", "LAST BUILD", "TOOL", "WHY IN NO CACHE")]
    cells += [(name + (f" ({n} of them)" if n > 1 else ""), *rest) for (name, *rest), n in counts.items()]
    widths = [max(len(c[i]) for c in cells) for i in range(4)]
    return "\n".join("  ".join(v.ljust(w) for v, w in zip(c, [*widths, 0])).rstrip() for c in cells)


HELP = """\
List what a commit would really build: the derivations that no cache of the flake
has and that have a build step, longest first. It reads only and builds nothing.
What this machine's own store already holds is left out as well.

A TARGET is a flake attribute, one derivation or a set of them
(checks.x86_64-linux, darwinConfigurations.stibnite.system), or a .drv path.
Without one it takes checks.<system>, which hold every host and home, for each
gated system. It runs on a Mac only, since its evaluations do not take the
evaluation lock of the NixOS hosts.
"""

EPILOG = """\
LAST BUILD is the last build on nixbot of a derivation with the same name,
versions left out, on the same system: from the builder's first log line to its
end, without the wait for a free slot. "<=" marks a time that may include that
wait. A busy machine makes either longer. The records are read over ssh; the
first call reads all of them, about half a minute.
Without ssh or the
network the list is still printed, and what is not known is said.
"""


def main():
    parser = argparse.ArgumentParser(
        prog="would-build", description=HELP, epilog=EPILOG, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("target", nargs="*", metavar="TARGET")
    parser.add_argument("--system", action="append", help="only this system, repeatable (default: every gated system)")
    parser.add_argument("--rev", help="this commit instead of the working copy")
    parser.add_argument("--no-hydra", action="store_true", help="do not ask Hydra about unchanged nixpkgs packages")
    parser.add_argument("--no-times", action="store_true", help="do not read nixbot's records over ssh")
    args = parser.parse_args()

    if os.path.exists("/etc/NIXOS"):
        raise RuntimeError("would-build does not take this NixOS host's evaluation lock, so its evaluations could run beside others; run it on a Mac")
    top = run(["git", "rev-parse", "--show-toplevel"], "finding the repository").stdout.strip()
    # Where the flake lies in the repository, empty at its top.
    folder = run(["git", "rev-parse", "--show-prefix"], "finding the flake's folder").stdout.strip().rstrip("/")
    query = [f"dir={folder}"] if folder else []
    if args.rev:
        query.append("rev=" + run(["git", "rev-parse", "--verify", f"{args.rev}^{{commit}}"], "finding the commit").stdout.strip())
    ref = f"git+file://{top}" + ("?" + "&".join(query) if query else "")
    facts = evaluate(FACTS, {"ref": ref}, "evaluating the flake")

    found = {}
    for target in args.target or [f"checks.{s}" for s in args.system or facts["systems"]]:
        if target.endswith(".drv"):
            found.setdefault(target, None)
        else:
            note(f"evaluating {target}")
            found.update(roots(ref, target))
    if not found:
        raise RuntimeError("no derivation to ask about")
    note(f"asking the caches about {len(found)} derivations")
    drvs = show(missing(list(found), facts["substituters"]))
    if args.system:
        drvs = {p: d for p, d in drvs.items() if d["system"] in args.system}
    if not drvs:
        print("Every output is in a cache or in this store. Nothing would be built.")
        return

    times = last_times({} if args.no_times else nixbot_times())
    rows, rest = select(drvs, times)
    listed = {r[0]: drvs[r[0]] for r in rows}
    names = {p: n for p, n in found.items() if n}
    why = reasons(ref, facts, listed, drvs, names, not args.no_hydra) if rows else {}
    if rows:
        print(table(rows, drvs, why))
    print(last_line(rows, rest))


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as failure:
        sys.exit(f"would-build: {failure}")
