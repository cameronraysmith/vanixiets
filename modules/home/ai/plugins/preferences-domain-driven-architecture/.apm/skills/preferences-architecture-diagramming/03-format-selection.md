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
Chapter 04 sends the rest elsewhere: event models to D2, type-theory notation to TikZ, sequences with rich message semantics to PlantUML, and module, workflow and data flow diagrams whose elements are not in the model to D2.
LikeC4's relationship lines can be solid, dashed or dotted, and dashed is the default, so set solid for synchronous and dotted for asynchronous communication explicitly.

Validate the whole model before rendering any view, and treat warnings as failures in CI (`likec4 validate --max-warnings 0`).
LikeC4 exports views as PNG, JPEG or Draw.io files and the model as JSON or Markdown, and generates Mermaid, D2, Dot and PlantUML sources.
Its command line has no direct SVG or PDF export; the `text-to-visual-iteration` skill describes the raster workflow this calls for.
Generated copies are build output: change the model, never the copy.

## D2 for one-off diagrams

D2 is the default for a one-off diagram that is not architecture: a process, a concept, a data structure, a figure for one document.

D2's features map directly to the visual conventions established in chapter 02.
Compositions implement semantic layers, and shape libraries and custom icon imports support shared stencils.
Node and edge labeling is a first-class feature with support for multi-line labels, tooltips, and structured node content, satisfying the "label everything" principle.
Arrow styles (directional, bidirectional) and line styles (solid, dashed, dotted) implement the synchronous/asynchronous line convention.

D2 produces native SVG output, integrating directly with the `text-to-visual-iteration` post-processing pipeline.
The `--layout elk` option provides hierarchical graph layout.
The `direction: right` and `direction: down` keywords control primary layout orientation.

Event models are also drawn in D2.
Their conventions (the six-color sticky note palette, actor swimlane pattern, per-step output) remain in `preferences-event-modeling` as domain-specific extensions of the general conventions here.

## Alternative formats

TikZ/PGF (via LaTeX) is the choice when the diagram requires mathematical notation, precise coordinate control, or integration with academic publications.
TikZ produces publication-quality output and supports arbitrary LaTeX typesetting within diagram elements.
The tradeoff is significantly higher authoring cost and a heavier compilation pipeline (LaTeX to PDF to SVG via dvisvgm or pdf2svg).
Use TikZ when the diagram will appear in a paper, thesis, or technical report where LaTeX is already the authoring medium.

Typst/CeTZ is an emerging alternative to TikZ with faster compilation and a more ergonomic language.
Consider it when the project already uses Typst for document authoring or when TikZ's compilation overhead is problematic.
It does not yet have the ecosystem depth of TikZ.

Mermaid is the choice for small flows written inline in markdown documentation.
GitHub, GitLab, and many documentation platforms render Mermaid inline without requiring a build step.
Mermaid's layout control is limited compared to D2, making it unsuitable for diagrams where precise positioning matters.
Use Mermaid for quick-reference diagrams in README files or inline documentation where the diagram is ancillary to prose.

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
| One-off diagram, not architecture | | primary | | | | | |
| Small flow inline in markdown | | | | | primary | | |
| Mathematical notation | | | primary | secondary | | | |
| Existing PlantUML pipeline | | | | | | primary | |
| Large graph auto-layout | | | | | | | primary |
| Event modeling swimlanes | | primary | | | | | |
| Academic publication | | | primary | secondary | | | |
| Nix module dependencies, modules not in the model | | primary | | | | | secondary |
| Throwaway sketch | | primary | | | secondary | | |
| Protocol sequences with rich message semantics | | secondary | | | secondary | primary | |

"Primary" means this format is the recommended first choice for the given factor.
"Secondary" means this format is a viable alternative when specific constraints favor it.
Empty cells mean the format is not recommended for that factor.

## Escalation path

Format migration is a normal part of the low-fidelity-first workflow.
A throwaway sketch, of architecture or anything else, should use the simplest format that communicates the idea.
An architecture diagram the project means to keep starts in the architecture model, however small.
For other diagrams, migration to a more expressive format is an investment made only after the design is validated.

When a sketch of architecture turns out to be worth keeping, move its elements into the architecture model instead of polishing the sketch.
When any other diagram starts as a quick Mermaid sketch in documentation and later needs more precise layout or semantic layers, migrate to D2.
When a D2 diagram needs mathematical typesetting, either embed LaTeX fragments in D2 labels (limited support) or migrate to TikZ for that specific diagram.

For diagrams outside the architecture model, the escalation path runs from lower expressiveness to higher expressiveness: Mermaid to D2 to TikZ.
Moving in the opposite direction (simplifying) is also valid when a complex format's capabilities are not being used.

## See also

- `text-to-visual-iteration` toolchain dispatch table for per-format compilation commands
- `text-to-visual-iteration/references/toolchains.md` for per-format flags and gotchas
- Chapter 02 for the visual conventions that all formats must implement
