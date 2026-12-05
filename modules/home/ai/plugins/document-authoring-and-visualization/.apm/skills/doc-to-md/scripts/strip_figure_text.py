"""Delete from Datalab markdown the paragraphs derived from each figure image.

Usage: strip_figure_text.py <markdown> <json>

The JSON output of the same conversion lists, in each Figure block, the
paragraphs the service produced from the image: labels printed inside the
figure and model-written descriptions. Those paragraphs follow the figure's
image link in the markdown. The image link and the document's own caption,
which is a separate block, are kept.
"""

import html
import json
import re
import sys


def figure_blocks(node):
    if isinstance(node, dict):
        if node.get("block_type") == "Figure":
            yield node
        for value in node.values():
            yield from figure_blocks(value)
    elif isinstance(node, list):
        for value in node:
            yield from figure_blocks(value)


def letters(text):
    return re.sub(r"[^a-z0-9]", "", text.lower())


def main(markdown_path, json_path):
    with open(markdown_path) as markdown_file:
        paragraphs = markdown_file.read().split("\n\n")
    with open(json_path) as json_file:
        document = json.load(json_file)

    removed = unmatched = 0
    for figure in figure_blocks(document):
        block_html = figure.get("html") or ""
        source = re.search(r'<img[^>]*src="([^"]+)"', block_html)
        figure_text = re.findall(r'<p class="img-text">(.*?)</p>', block_html, re.S)
        if not source or not figure_text:
            continue
        link = f"]({source.group(1)})"
        at = next((i for i, p in enumerate(paragraphs) if link in p), None)
        if at is None:
            unmatched += len(figure_text)
            continue
        for position, printed in enumerate(figure_text):
            expected = letters(html.unescape(re.sub(r"<[^>]+>", "", printed)))[:12]
            following = at + 1 < len(paragraphs) and letters(paragraphs[at + 1])
            if following and following.startswith(expected):
                del paragraphs[at + 1]
                removed += 1
            else:
                unmatched += len(figure_text) - position
                break

    with open(markdown_path, "w") as markdown_file:
        markdown_file.write("\n\n".join(paragraphs))
    print(f"removed={removed} unmatched={unmatched}")
    return 1 if unmatched else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1], sys.argv[2]))
