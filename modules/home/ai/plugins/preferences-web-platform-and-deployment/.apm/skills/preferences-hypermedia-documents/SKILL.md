---
name: preferences-hypermedia-documents
description: Standalone hypermedia document authoring with Open Props, CUBE CSS, progressive enhancement, inline SVG, MathML, scroll-snap presentations, and web component islands (plain custom elements) for canvas, WebGPU and charts. Load when creating HTML documents, slide presentations, interactive experiments, data visualizations, or SVG diagrams without a server backend.
---

# Hypermedia documents

For a document that is complete when it is written: a report, slides, a visualization, a demo or an experiment, served from a static host or opened as a file.
When it needs state on a server, live data, sign-in or computing in a backend, it becomes an application: `preferences-hypermedia-development`.
Its CSS then stays as it is.

## Pages

| Read | When |
|---|---|
| [03-document-composition.md](03-document-composition.md) | The document contains figures, SVG or mathematics, or replaces one made with Typst or LaTeX |
| [04-presentations.md](04-presentations.md) | You make slides |
| the `preferences-hypermedia-development` skill's `04-css-architecture.md` | You write CSS: tokens, layers, themes and layout classes |
| the `preferences-hypermedia-development` skill's `05-web-components.md` | A chart, canvas or WebGPU view has to live in the page: a complete plain element, its traps, and when Rocket fits |

## Rules

- **The document can be read as plain HTML.**
  Each layer above that, first CSS, then script, then components, may be missing without taking content away.
- **Whatever hides or dims content also says when it does not apply**: put it behind `@supports`, behind a class that the script itself sets, and inside `@media screen`.
  Otherwise the content stays hidden in a browser without the feature, or in print.
- Every section has an `id`, so that it can be linked.
- **Accessibility comes from the HTML, and no later layer may take it away.**
  Set `lang`, nest headings in order, give images an `alt` text, and use the elements that already work from the keyboard: `<button>`, `<details>`, `<dialog>`, `popover`, and form fields with their own validation.
  After adding CSS, script or a component, try the keyboard, watch the focus, and check what a screen reader is given.
- **CSS before script.**
  `preferences-web-platform-foundations` lists what really needs JavaScript, and how to look up browser support.
- **No build step while writing.**
  Bundling and minifying are for distribution only.
- A component is for a canvas or a library that draws for itself, and does not take over the document's layout or navigation.
  Inside the element, put what a reader without script should see, such as a static image or a table.
- When a choice gives up one of the 15 properties in `preferences-web-platform-foundations`, say which and for what.
- Motion respects `prefers-reduced-motion`.

## What to use for which purpose

| Purpose | Usually needs | Structure |
|---|---|---|
| Experiment | HTML and only the feature under test | One file |
| Presentation | Scroll snapping, a little script for keys, print rules | One file, or a directory when it has figures |
| Visualization | CSS grid, a component for each chart, SVG files | Directory |
| Interactive demo | View transitions, components | Directory, or one page for each step |

## Files

- **One file** is easiest to pass on.
  Use it up to about 500 lines, with inline `<style>`, `<script type="module">` and SVG.
- **A directory** has `index.html`, `styles/`, `scripts/`, `components/`, `assets/` and `vendor/`.
  Script modules find libraries through an import map, without a bundler:

  ```html
  <script type="importmap">
  { "imports": { "echarts": "./vendor/echarts.esm.min.js" } }
  </script>
  <script type="module" src="./scripts/main.js"></script>
  ```

- **Browsers load no module files from `file://`.**
  A document that people open by double click keeps its script inline and imports nothing; anything else needs a server, for which `python3 -m http.server --bind 127.0.0.1` is enough.
- **To work offline**, everything it loads lies in `vendor/`: tokens, fonts and libraries.
  From a CDN, load only pinned versions.
- **Several pages** are plain links between HTML files.
  `@view-transition { navigation: auto; }` in the CSS of both pages animates the change, for pages of the same origin.
  Not every browser in use has it, so the pages must work without it; `preferences-web-platform-foundations`, "What browsers support", has the lookup.
