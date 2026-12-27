"""Check that every image the markdown files show exists.

Usage: check_image_links.py <markdown file> ...

Reads both forms: ![caption](file) and the src of <img> and <embed>, which
pandoc writes for a figure. A path is relative to the file that names it;
links to the web are skipped. Prints

  image links=<n> missing=<n>: <markdown file>: <image> ...

and exits 1 when an image is missing. The number is to be compared with the
figures of the paper: none found is no pass for a paper that has some.
"""

import os
import re
import sys
import urllib.parse

MARKDOWN_IMAGE = re.compile(r"!\[(?:\\.|[^\[\]\\]|\[(?:\\.|[^\[\]\\])*\])*\]\(\s*(?:<([^<>\n]*)>|([^()\s]*(?:\([^()\s]*\)[^()\s]*)*))", re.DOTALL)
HTML_IMAGE = re.compile(r"""<(?:img|embed)\b[^>]*?\bsrc=["']([^"']*)["']""", re.DOTALL | re.IGNORECASE)


def links(text):
    return [a or b for a, b in MARKDOWN_IMAGE.findall(text)] + HTML_IMAGE.findall(text)


def main(paths):
    total, missing = 0, []
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as f:
            found = links(f.read())
        for link in found:
            if re.match(r"(?:https?:|data:|//)", link):
                continue
            total += 1
            folder = os.path.dirname(path)
            if not any(os.path.isfile(os.path.join(folder, name)) for name in (link, urllib.parse.unquote(link))):
                missing.append(f"{path}: {link}")
    print(f"image links={total} missing={len(missing)}:{''.join(f' {m}' for m in missing)}")
    return 1 if missing else 0


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: check_image_links.py <markdown file> ...")
    sys.exit(main(sys.argv[1:]))
