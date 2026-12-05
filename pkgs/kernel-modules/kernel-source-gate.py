"""Compare an out-of-tree module's kernel sources with their recorded state.

`deps` runs in the module build after make and lists the kernel files kbuild
recorded as dependencies of the given objects, each with the configuration
options fixdep found in it. `manifest` computes the module's source manifest
from the kernel and the build, and with --recorded fails naming every item
that differs.
"""

import argparse
import hashlib
import json
import os
import sys

README = "pkgs/kernel-modules/README.md"
RECORD = "nix run .#record-kernel-module-sources"
WILDCARD = "$(wildcard include/config/"


def kbuild_deps(cmd_file, root, maps):
    """Map each dependency in a kbuild .cmd file to the options it references."""
    deps, current, in_deps = {}, None, False
    with open(cmd_file) as f:
        for raw in f:
            line = raw.strip()
            if line.startswith("source_"):
                current = tree_path(line.split(":=", 1)[1].strip(), root, maps)
                if current is not None:
                    deps.setdefault(current, set())
                continue
            if line.startswith("deps_"):
                in_deps = True
                continue
            if not in_deps:
                continue
            token = line.rstrip("\\").strip()
            if token.startswith(WILDCARD):
                if current is not None:
                    deps[current].add("CONFIG_" + token[len(WILDCARD):].rstrip(")"))
            elif token:
                current = tree_path(token, root, maps)
                if current is not None:
                    deps.setdefault(current, set())
            if not line.endswith("\\"):
                in_deps = False
    return deps


def tree_path(path, root, maps):
    path = os.path.normpath(os.path.join(root, path))
    for prefix, target in maps:
        if path.startswith(prefix):
            return target + path[len(prefix):]
    return None


def sha256(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def patched_paths(patch):
    """Tree paths named by the diff headers of a -p1 kernel patch."""
    paths = set()
    with open(patch, errors="replace") as f:
        for line in f:
            if line.startswith(("--- ", "+++ ")):
                name = line[4:].split("\t")[0].strip()
                if name != "/dev/null":
                    paths.add(name.split("/", 1)[1] if "/" in name else name)
    return sorted(paths)


def read_config(path):
    values = {}
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line.startswith("CONFIG_") and "=" in line:
                name, value = line.split("=", 1)
                values[name] = value
            elif line.startswith("# CONFIG_") and line.endswith(" is not set"):
                values[line[2:-len(" is not set")]] = "n"
    return values


def read_symvers(path):
    exports = {}
    with open(path) as f:
        for line in f:
            fields = line.rstrip("\n").split("\t")
            exports[fields[1]] = [fields[3], fields[4] if len(fields) > 4 else ""]
    return exports


def manifest(args):
    with open(args.deps) as f:
        deps = json.load(f)
    errors = []
    files, options = {}, set(args.select)
    for path in sorted(deps):
        if not path.startswith(tuple(args.prefix)):
            continue
        options.update(deps[path])
        src = os.path.join(args.tree, path)
        if not os.path.isfile(src):
            continue  # the module's own file, pinned with its source
        files[path] = sha256(src)
        dev = os.path.join(args.dev_source, path)
        if os.path.isfile(dev):
            if sha256(dev) != files[path]:
                errors.append(f"{path} differs between kernel.src and kernel.dev's source tree")
        elif path.endswith(".h") and path.startswith(tuple(args.dev_header)):
            errors.append(f"{path} is missing from kernel.dev's source tree")
    for patch in args.kernel_patch:
        for path in patched_paths(patch):
            if path.startswith(tuple(args.unpatched)):
                errors.append(f"kernel patch {os.path.basename(patch)} touches {path}, which the module compiles from kernel.src")
    watched = {}
    for path in args.watched:
        src = os.path.join(args.tree, path)
        watched[path] = sha256(src) if os.path.isfile(src) else "absent"
    config = read_config(args.config)
    exports = read_symvers(args.symvers)
    with open(args.imports) as f:
        imports = sorted(set(f.read().split()))
    symbols = {}
    for name in imports:
        if name in exports:
            symbols[name] = exports[name]
        else:
            errors.append(f"symbol {name}: imported, but the kernel does not export it")
    return {
        "kernel": args.kernel,
        "files": files,
        "watched": watched,
        "config": {name: config.get(name, "n") for name in sorted(options)},
        "symbols": symbols,
    }, errors


def render(data):
    """One entry per line, so a re-recording diffs entry by entry."""
    out = ["{", f'  "kernel": {json.dumps(data["kernel"])},']
    sections = ["files", "watched", "config", "symbols"]
    for i, section in enumerate(sections):
        items = data[section]
        out.append(f'  "{section}": {{')
        for j, key in enumerate(sorted(items)):
            comma = "," if j < len(items) - 1 else ""
            out.append(f"    {json.dumps(key)}: {json.dumps(items[key])}{comma}")
        out.append("  }" + ("," if i < len(sections) - 1 else ""))
    out.append("}")
    return "\n".join(out) + "\n"


def differences(recorded, actual):
    found = []
    labels = {"files": "file", "watched": "watched file", "config": "config", "symbols": "symbol"}
    for section, label in labels.items():
        old, new = recorded.get(section, {}), actual[section]
        for key in sorted(set(old) | set(new)):
            if key not in new:
                found.append(f"{label} {key}: recorded, now absent")
            elif key not in old:
                found.append(f"{label} {key}: {json.dumps(new[key])}, not recorded")
            elif old[key] != new[key]:
                found.append(f"{label} {key}: recorded {json.dumps(old[key])}, now {json.dumps(new[key])}")
    return found


def main():
    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="mode", required=True)
    d = sub.add_parser("deps")
    d.add_argument("--root", required=True)
    d.add_argument("--map", action="append", default=[])
    d.add_argument("cmd_files", nargs="+")
    m = sub.add_parser("manifest")
    for name in ("name", "kernel", "tree", "dev-source", "config", "symvers", "deps", "imports", "out"):
        m.add_argument(f"--{name}", required=True)
    for name in ("prefix", "watched", "select", "dev-header", "kernel-patch", "unpatched"):
        m.add_argument(f"--{name}", action="append", default=[])
    m.add_argument("--recorded")
    args = parser.parse_args()

    if args.mode == "deps":
        maps = [(p, t) for p, t in (entry.split("=", 1) for entry in args.map)]
        merged = {}
        for cmd_file in args.cmd_files:
            for path, opts in kbuild_deps(cmd_file, args.root, maps).items():
                merged.setdefault(path, set()).update(opts)
        json.dump({p: sorted(o) for p, o in sorted(merged.items())}, sys.stdout, indent=2)
        print()
        return 0

    actual, errors = manifest(args)
    with open(args.out, "w") as f:
        f.write(render(actual))
    if args.recorded:
        with open(args.recorded) as f:
            recorded = json.load(f)
        errors += differences(recorded, actual)
        if errors:
            print(f"{args.name}: Linux {args.kernel} differs from the kernel sources this module "
                  f"was revalidated against (Linux {recorded.get('kernel')}):", file=sys.stderr)
    elif errors:
        print(f"{args.name}: the kernel's sources cannot be recorded:", file=sys.stderr)
    if errors:
        for line in errors:
            print(f"  {line}", file=sys.stderr)
        print(f"Revalidate as {README} says, then re-record with: {RECORD}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
