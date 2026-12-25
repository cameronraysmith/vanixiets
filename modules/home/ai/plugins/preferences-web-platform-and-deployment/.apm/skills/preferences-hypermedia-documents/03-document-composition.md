# Figures, SVG and mathematics

## Where a figure comes from

- **A designed or mathematical figure** is made in Typst, with CeTZ for shapes and Fletcher for nodes and arrows, and embedded as SVG.
  This includes commutative and Feynman diagrams.
- **A small graphic, or one that follows the document's theme or is animated**, is written as SVG by hand.
- `preferences-architecture-diagramming` names the format for the other kinds.

### Figures made in Typst

The document stays HTML; Typst makes only the figure inside it.

```typst
#set page(width: auto, height: auto, margin: 4pt, fill: none)
#let ink = if sys.inputs.at("theme", default: "light") == "dark" { white } else { black }
#set text(fill: ink)
```

```bash
typst compile --format svg flow.typ flow-light.svg
typst compile --format svg --input theme=dark flow.typ flow-dark.svg
```

- The page takes the figure's own size, and a margin of a few points keeps strokes at the edge from being cut off.
- Keep the `.typ` source beside the SVG, and change the source, never the SVG.
- Embed it with `<img>` and an `alt` text that says what the figure shows, because Typst draws labels as shapes and not as text.
- Its colours are fixed when it is compiled, and the page's theme does not reach them, hence one file for each theme.
  `<picture>` with `prefers-color-scheme` selects by the system's setting.
  If the page has a theme switch of its own, include both images and show one with CSS, by `data-theme`.

## Embedding SVG

| Way | The page's theme reaches it | Use |
|---|---|---|
| `<img src="figure.svg">` | No | A finished figure |
| Inline `<svg>` | Yes, all CSS | A graphic that follows the theme or is animated |
| `<svg><use href="sprites.svg#check"/></svg>` | Only inherited values: `currentColor` and custom properties | Icons and repeated symbols |
| CSS `background-image` | No | Decoration without meaning |

- `<use>` with another file works only from the same origin, and not from `file://`; a document that is opened as a file has its symbols inline.
- An SVG loaded with `<img>` runs no script and loads no other file, so its fonts and images are inside it.
  One written by hand can still have colours for dark mode, from a `prefers-color-scheme` query in its own `<style>`.

By hand, write a `viewBox` and no fixed size, `currentColor` for lines and text, and custom properties with a fallback, such as `var(--color-surface, #f0f0f0)`.
Animate it with CSS, not with SMIL elements such as `<animate>`.
A graphic with meaning gets `role="img"` and an `aria-labelledby` that names its `<title>` and `<desc>`.
Ids are shared by the whole page, so two inline SVGs must not both define `#arrow`.
Files from a drawing program may go through `svgo`, but only with the configuration in `text-to-visual-iteration`, because its defaults remove what gives the picture a name for screen readers; check that the `viewBox` is still there.

A formula inside an inline SVG goes into `<foreignObject>` as MathML.

## Mathematics

Use MathML: every current browser renders it, without a library.

- Convert LaTeX when writing, not in the reader's browser: temml, KaTeX with `output: "mathml"`, or latex2mathml in Python.
  Keep the LaTeX beside the result, for example in an `<annotation encoding="application/x-tex">`.
- KaTeX's or MathJax's own rendering is for documents that need macros or notation which MathML does not cover.
- For the same appearance everywhere, ship a font with a mathematical table, such as STIX Two Math or Latin Modern Math, and set it with `math { font-family: "STIX Two Math", math; }`.

## Coming from Typst or Beamer

| There | Here |
|---|---|
| Slide, frame | `<section class="slide">` (`04-presentations.md`) |
| `#pause`, `\pause` | Steps shown by script (`04-presentations.md`) |
| CeTZ, Fletcher, TikZ | The same source, compiled to SVG |
| Footnote | A `popover` with anchor positioning, or a plain list at the end where it must print |
| Theorem and similar | A block class, with `data-kind="lemma"` for the variant |
| Bibliography | A list in the footer, linked from the text |
| Slide numbers | CSS counters |
| PDF | Print rules and the browser's print dialog |

HTML does not give Typst's control over line and page breaks: when the PDF is the real product, write it in Typst.
