# Format selection

The format selection decision tree determines which diagramming tool to use based on three factors: the diagram's purpose, its intended audience and distribution medium, and the available toolchain.
This chapter establishes the decision framework; the `text-to-visual-iteration` skill provides compilation details for each format.

## One model with many views for architecture

For architecture diagrams, the default is a model-based tool: one typed model of the system, drawn in many views and validated as a whole.
Each element and relationship is declared once, with a kind the model defines, and each view selects what it shows.
A renamed or removed element therefore changes every view that shows it, where separate diagram files drift apart unnoticed.
The default holds from the first architecture diagram the project means to keep, because the second one is then another view rather than a second description of the system.
A throwaway sketch is the exception: draw it in the simplest format that communicates the idea.

[LikeC4](https://likec4.dev) is today's example of such a tool, and the default rests on the properties above rather than on the product.
Its model declares its own element and relationship kinds with their shapes and styles, which supports the stencil library concept of chapter 02.
Its views cover most diagram categories of chapter 04: element views for the C4 levels and context maps, deployment views for topology, and dynamic views for ordered interactions, drawn as a diagram or a sequence.
Chapter 04 sends the rest elsewhere: event models, and module, workflow and data flow diagrams whose elements are not in the model, to Mermaid or Typst, type-theory notation to Typst, and sequences with rich message semantics to PlantUML.
LikeC4's relationship lines can be solid, dashed or dotted, and dashed is the default, so set solid for synchronous and dotted for asynchronous communication explicitly.

Validate the whole model before rendering any view, and treat warnings as failures in CI (`likec4 validate --max-warnings 0`).
LikeC4 exports views as PNG, JPEG or Draw.io files and the model as JSON or Markdown, and generates Mermaid, D2, Dot and PlantUML sources.
Its command line has no direct SVG or PDF export; the `text-to-visual-iteration` skill describes the raster workflow this calls for.
Generated copies are build output: change the model, never the copy.

## Typst for designed figures, Mermaid for quick ones

A new diagram that is not architecture is made in one of two formats.

Typst is the choice for a designed figure: one that needs mathematical notation, precise coordinate control or a finished look, such as a plate diagram of a probabilistic model or a figure for a paper.
CeTZ draws shapes and curves by coordinates, and Fletcher draws nodes and arrows.
Typst produces native SVG and PDF output, integrating directly with the `text-to-visual-iteration` post-processing pipeline.

Mermaid is the choice for quick diagrams: a sketch, or a small flow written inline in markdown documentation.
GitHub, GitLab, and many documentation platforms render Mermaid inline without requiring a build step.
Mermaid's layout control is limited, making it unsuitable for diagrams where precise positioning matters.
Use Mermaid for quick-reference diagrams in README files or inline documentation where the diagram is ancillary to prose.

An event model's picture is drawn in either of the two.
Its conventions (the six-color sticky note palette, actor swimlane pattern, per-step output) remain in `preferences-event-modeling` as domain-specific extensions of the general conventions here.

## Other formats

D2 and TikZ stay for figures that already exist in them and for projects that use them.

D2's features map directly to the visual conventions established in chapter 02.
Compositions implement semantic layers, and shape libraries and custom icon imports support shared stencils.
Node and edge labeling is a first-class feature with support for multi-line labels, tooltips, and structured node content, satisfying the "label everything" principle.
Arrow styles (directional, bidirectional) and line styles (solid, dashed, dotted) implement the synchronous/asynchronous line convention.
D2 produces native SVG output, the `--layout elk` option provides hierarchical graph layout, and the `direction: right` and `direction: down` keywords control primary layout orientation.

TikZ/PGF (via LaTeX) produces publication-quality output and supports arbitrary LaTeX typesetting within diagram elements.
The tradeoff is significantly higher authoring cost and a heavier compilation pipeline (LaTeX to PDF to SVG via dvisvgm or pdf2svg).

PlantUML is a legacy choice that remains relevant when integrating with existing PlantUML-based documentation pipelines or when team members are already proficient with it.
For new work, prefer the defaults above unless PlantUML offers a specific diagram type (e.g., sequence diagrams with extensive message semantics) that they do not yet support well.

Graphviz is the choice for graph-theoretic diagrams where automatic layout of complex node-edge relationships is the primary concern.
Graphviz excels at large dependency graphs, call graphs, and state machines where manual layout would be impractical.
Its styling capabilities are limited compared to D2.

The decision table is not exhaustive.
If additional formats emerge (e.g., Excalidraw's text format, Pikchr), evaluate them against the same factors before adoption.

## Decision table

| Factor | Model-based (e.g. LikeC4) | D2 | TikZ/PGF | Typst/CeTZ | Mermaid | PlantUML | Graphviz |
|---|---|---|---|---|---|---|---|
| Architecture (C4, deployment) | primary | | | | | | |
| Interactions between modeled elements | primary | | | | | secondary | |
| Designed one-off figure, not architecture | | secondary | | primary | | | |
| Quick one-off diagram, not architecture | | secondary | | | primary | | |
| Small flow inline in markdown | | | | | primary | | |
| Mathematical notation | | | secondary | primary | | | |
| Existing PlantUML pipeline | | | | | | primary | |
| Large graph auto-layout | | | | | | | primary |
| Event modeling swimlanes | | secondary | | secondary | primary | | |
| Academic publication | | | secondary | primary | | | |
| Nix module dependencies, modules not in the model | | secondary | | | primary | | secondary |
| Throwaway sketch | | secondary | | | primary | | |
| Protocol sequences with rich message semantics | | secondary | | | secondary | primary | |

"Primary" means this format is the recommended first choice for the given factor.
"Secondary" means this format is a viable alternative when specific constraints favor it; for D2 and TikZ, that the project already uses them.
Empty cells mean the format is not recommended for that factor.

## Escalation path

Format migration is a normal part of the low-fidelity-first workflow.
A throwaway sketch, of architecture or anything else, should use the simplest format that communicates the idea.
An architecture diagram the project means to keep starts in the architecture model, however small.
For other diagrams, migration to a more expressive format is an investment made only after the design is validated.

When a sketch of architecture turns out to be worth keeping, move its elements into the architecture model instead of polishing the sketch.
When any other diagram starts as a quick Mermaid sketch in documentation and later needs more precise layout, a finished look or mathematical typesetting, redraw it in Typst.
A diagram that already exists in D2 or TikZ stays in its format.

For diagrams outside the architecture model, the escalation path runs from lower expressiveness to higher expressiveness: Mermaid to Typst.
Moving in the opposite direction (simplifying) is also valid when a complex format's capabilities are not being used.

## See also

- `text-to-visual-iteration` toolchain dispatch table for per-format compilation commands
- `text-to-visual-iteration/references/toolchains.md` for per-format flags and gotchas
- Chapter 02 for the visual conventions that all formats must implement
