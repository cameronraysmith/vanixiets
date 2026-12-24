---
name: text-to-visual-iteration
description: >
  Mechanical workflow for iterative compilation and refinement of text-based
  visual specifications (tikz/pgf, typst/cetz, d2, mermaid, plantuml, graphviz,
  model-based tools such as likec4, and similar text-to-visual languages) into
  rendered output (SVG, PNG, PDF).
  Covers the compile-inspect-refine iteration loop using both SVG text inspection
  and multimodal bitmap vision for dual-channel feedback. Use when authoring,
  compiling, or iteratively refining any text-to-visual pipeline, choosing output
  formats, setting up build artifact directories, post-processing SVG output
  (svgo, resvg, rsvg-convert), or optimizing layout and graphical properties through
  successive compilation cycles.
---

# Text-to-visual iteration

How to compile a picture from text, convert it without damage, and check it by looking at it.
Which tool draws which picture is decided in `preferences-architecture-diagramming`, and what makes a picture readable in `scientific-visualization`.

## Files

The source is tracked in git.
Everything rendered goes into an ignored directory such as `build/`, and is never edited; change the source.
From one source make SVG for the web, PDF for documents, and PNG where only a bitmap works and for your own look at the result.

## Compile

| Source | SVG | PNG and PDF |
|---|---|---|
| Typst (`.typ`) | `typst compile --format svg in.typ out.svg` | `typst compile --format png --ppi 300 in.typ out.png`, `typst compile in.typ out.pdf` |
| D2 (`.d2`) | `d2 --layout elk in.d2 out.svg` | `d2 --layout elk in.d2 out.png`, the same with `out.pdf` |
| Mermaid (`.mmd`) | `mmdc -i in.mmd -o out.svg` | `mmdc -i in.mmd -o out.png -s 2`, `mmdc -i in.mmd -o out.pdf` |
| Graphviz (`.gv`) | `dot -Tsvg in.gv -o out.svg` | `dot -Tpng -Gdpi=300 in.gv -o out.png`, `dot -Tpdf in.gv -o out.pdf` |
| PlantUML (`.puml`) | `plantuml -tsvg -o build in.puml` | the same with `-tpng` or `-tpdf` |
| LaTeX, TikZ (`.tex`) | see the reference page | `latexmk -pdf -interaction=nonstopmode in.tex`, then `pdftocairo -png -r 300 -singlefile in.pdf out` |
| LikeC4 (`.c4`) | none | `likec4 export png -o build src/`, see "Model-based tools" |

Read [references/toolchains.md](references/toolchains.md) when a command above fails, when labels must stay searchable text, and for TikZ, multi-page Typst files, LikeC4 and Mermaid without a browser.

## Convert an SVG without losing its labels

**Let the tool that drew a D2 or Mermaid picture also write its PNG and PDF.**
`resvg` and `rsvg-convert` succeed on these SVGs and give a wrong picture:

- Mermaid puts the labels of many kinds of diagram, flowcharts among them, into `<foreignObject>`, which both leave out, so every such label is missing; labels that are text, as in sequence diagrams, appear in another font.
- D2 embeds its fonts, which both ignore; the text appears in another font and no longer fits what was measured for it.

For SVG from Graphviz, Typst or written by hand:

```bash
resvg in.svg out.png --width 1200      # 1200 for web and slides, 2400 for print
rsvg-convert --format pdf --output out.pdf in.svg
```

`svgo` makes an SVG for the web smaller and is not needed for anything else.
**With its defaults it removes ids that nothing in the file refers to by `#`, and `role="img"`.**
A figure named with `role="img"` and `aria-labelledby` then has no name for a screen reader, and CSS or a script that uses an id stops working.
Use this `svgo.config.mjs` for such files; `--config` takes a file, not JSON on the command line:

```js
export default {
  plugins: [
    { name: "preset-default",
      params: { overrides: {
        cleanupIds: false,
        removeUnknownsAndDefaults: { keepRoleAttr: true, keepAriaAttrs: true },
      } } },
  ],
};
```

```bash
svgo --config svgo.config.mjs in.svg -o out.svg
```

## Check every picture by looking at it

Nobody hands over a picture they have not looked at.
A compiler that reports success says nothing about overlaps, missing labels or a wrong font.

1. Compile, and make a PNG by the route above.
2. Look at the whole picture at the size at which it will be shown.
3. Look at it enlarged, part by part, for example with `magick out.png -crop 50%x50% part-%d.png`.
4. Correct the source, not the SVG, and repeat until a full look finds nothing or the person accepts it.

Look for:

- **Labels:** all there, in the intended font, not cut off, not crossed by a line, not on top of one another, readable at the final size.
- **Arrows:** a line meets its arrowhead along the head's axis; it ends at the middle of the base of a closed head, and at the tip of an open one.
  A curve that arrives at a slant under a fixed head, or a line that runs through a closed head to its tip, is a fault; turn the head or change the curve.
- **Layout:** no element outside the frame, even spacing, and what matters most is seen first.
- **Content:** every element and connection of the source is there and is the one meant.
- **Color and contrast:** the limits in `scientific-visualization`; for a figure of data, its whole list.

Read the SVG as text for what the eye judges badly: exact color values, coordinates, alignment, and whether two boxes overlap.
`grep -c '<text' out.svg` says whether labels are text at all; Typst and most PDF converters draw them as shapes.

## Model-based tools

LikeC4 compiles a whole model into many views, so check it as a whole:

1. `likec4 validate --max-warnings 0 src/` first, and stop on any error or warning.
   Without the option warnings pass, and `likec4 export` writes pictures even from a model with errors.
2. Export one PNG for each view.
3. Look at every view that shows a changed element, not only the one you meant to change.
4. For the structure, read `likec4 export json`, or generate D2 or Mermaid copies.
   A copy is laid out by its own tool, so it shows elements and labels but not the positions of the view.
   Copies are build output: write them into the ignored directory with `-o`, and never edit them.
