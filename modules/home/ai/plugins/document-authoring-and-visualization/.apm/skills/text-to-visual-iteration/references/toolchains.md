# Traps of the single tools

Tried with Typst 0.15.1, D2 0.12.0, Graphviz 15.1.1, mermaid-cli 12.2.0, PlantUML 1.2026.10, LikeC4 1.62.0, svgo 4.1.0, resvg 0.51.0, librsvg 2.63.4, dvisvgm 3.6 and MuPDF 1.28.5.

## Labels as text or as shapes

A label is either a `<text>` element, which search and screen readers can find, or a drawn shape that only looks like letters.

| Route | Labels |
|---|---|
| `typst compile --format svg` | Shapes |
| `pdf2svg`, `pdftocairo -svg`, `dvisvgm --no-fonts` | Shapes |
| `mutool draw -F svg` | Shapes, unless `-O text=text` is given |
| `dvisvgm --font-format=woff2` from a DVI file | Text, with embedded fonts |
| D2, Graphviz, PlantUML | Text |
| Mermaid | HTML inside `<foreignObject>` in flowcharts and in class, state, ER, mind-map and event-model diagrams; text in sequence, Gantt and pie diagrams |

To keep text from Typst or TikZ, compile to PDF and convert that:

```bash
mutool draw -F svg -O text=text -o out%d.svg in.pdf
```

- With several pages `-o` needs the `%d`, or all pages land in one broken file without an error; page 1 is `out1.svg`.
- The result names its fonts and does not embed them, so a viewer without them substitutes others; look at it.
- In a PDF made by TeX the spaces between words are gaps, so "effective field" becomes "effectivefield": search for single words.
- Do not use `dvisvgm --pdf` for this: it loses letters where a font joins two into one, and "effective field office" became "efectiv e feld ofce".

## Typst

- A document with several pages needs a page number in the output name, `typst compile --format svg in.typ 'out-{p}.svg'`; without it Typst stops with an error.
- For a figure, `#set page(width: auto, height: auto, margin: 4pt)` gives the page the figure's size.

## LaTeX and TikZ

- `\documentclass[tikz]{standalone}` crops to the figure.
- Two routes to SVG: `latexmk -pdf` and then one of the PDF converters above, needed for PNG, JPEG or PDF images; or `latex` and then `dvisvgm --font-format=woff2 in.dvi -o out.svg` (text) or `dvisvgm --no-fonts in.dvi -o out.svg` (shapes). Without either option browsers show the labels in another font.

## D2

- The default layout is `dagre`; `elk` is better for larger graphs and routes edges at right angles.
  `tala` is built in as well.
- `--dark-theme` adds a dark variant to the same SVG; colors set in the source stay as they are.

## Graphviz

- Set the font for all three kinds, or the labels of edges and of the graph stay in Times:
  `graph [fontname="sans-serif"]; node [fontname="sans-serif"]; edge [fontname="sans-serif"];`
- `dot` for hierarchies, `neato` or `fdp` for undirected graphs, `circo` for rings, `sfdp` for more than about 1,000 nodes.
- With `neato`, `fdp` and `sfdp`, `overlap=false` keeps nodes apart and `splines=true` leads edges around them.

## Mermaid

- `mmdc` needs a browser.
  When it reports `Could not find chrome-headless-shell`, set `PUPPETEER_EXECUTABLE_PATH` to an installed Chrome or headless shell.
  In a container that runs as root, pass `-p` a file with `{"args": ["--no-sandbox"]}`, and only for diagrams you trust.
- The size of a PNG is set with `-s <factor>` or `--size <pixels>`; the older `-w` is an unknown option in version 12.
- When another program must read the SVG, a configuration with `{"htmlLabels": false, "flowchart": {"htmlLabels": false}}`, given with `-c`, writes the labels of a flowchart as text.
  resvg then showed them, but the line ran through the edge labels, so look at the result.

## PlantUML

- `-o` is relative to the directory of the source file, not to the current one, and `!include` as well.
- A large diagram needs more memory: `JAVA_TOOL_OPTIONS=-Xmx1g`.

## LikeC4

- PNG and JPEG are screenshots taken through Playwright, which must have its browser.
- `likec4 export` writes `png`, `jpg`, `json`, `markdown` and `drawio`; `likec4 gen` writes `mermaid`, `dot`, `d2` and `plantuml`, next to the sources unless `-o` names a directory.
  There is no SVG or PDF; where a vector picture is required, compile a generated D2 or Dot file and accept its different layout.
- A dynamic view is exported as a diagram; `likec4 export png --seq` draws dynamic views as sequences.
