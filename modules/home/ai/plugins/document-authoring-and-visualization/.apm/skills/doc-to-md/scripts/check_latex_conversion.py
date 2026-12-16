"""Check pandoc's markdown from an arXiv LaTeX source for what it lost silently.

  check_latex_conversion.py --markdown <md> [--pandoc-log <stderr of pandoc>]

Prints one line per measure and exits 1 when any of them fails:

  citations cited=<n> entries=<n> unresolved=<keys>

A citation resolves when the References list that latex_prepass.py keyed has
an entry with its key, or pandoc's --citeproc bibliography has ref-<key>; a
key that --citeproc reported as not found in the pandoc log is unresolved.
"""

import argparse
import json
import re
import subprocess
import sys

CITEPROC_MISSING = re.compile(r"Citeproc: citation (\S+) not found")


def stringify(node):
    if isinstance(node, list):
        return "".join(stringify(n) for n in node)
    if not isinstance(node, dict):
        return ""
    kind = node.get("t")
    if kind == "Str":
        return node["c"]
    if kind in ("Space", "SoftBreak", "LineBreak"):
        return " "
    return stringify(node.get("c", []))


def walk(node, visit):
    if isinstance(node, dict):
        visit(node)
        for value in node.values():
            walk(value, visit)
    elif isinstance(node, list):
        for value in node:
            walk(value, visit)


def citations(markdown, log):
    run = subprocess.run(["pandoc", "--from", "markdown", "--to", "json", markdown], capture_output=True, check=True)
    blocks = json.loads(run.stdout)["blocks"]
    cited, entries = set(), set()

    def visit(node):
        kind = node.get("t")
        if kind == "Cite":
            cited.update(c["citationId"] for c in node["c"][0])
        elif kind == "Div" and node["c"][0][0].startswith("ref-"):
            entries.add(node["c"][0][0][len("ref-"):])

    walk(blocks, visit)
    in_references = False
    for block in blocks:
        if block["t"] == "Header":
            in_references = stringify(block["c"][2]).strip().casefold() == "references"
        elif in_references and block["t"] == "DefinitionList":
            entries.update(stringify(term).strip() for term, _ in block["c"])
    missing = set(CITEPROC_MISSING.findall(log))
    unresolved = sorted((cited - entries) | missing)
    print(f"citations cited={len(cited | missing)} entries={len(entries)} unresolved={','.join(unresolved) or '-'}")
    return not unresolved


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--markdown", required=True)
    parser.add_argument("--pandoc-log")
    args = parser.parse_args()
    log = ""
    if args.pandoc_log:
        with open(args.pandoc_log, encoding="utf-8", errors="replace") as f:
            log = f.read()
    ok = citations(args.markdown, log)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
