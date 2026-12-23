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

Mechanical workflow for compiling text-based visual specifications into rendered output and iteratively refining them through a dual-feedback loop combining structural SVG inspection with multimodal bitmap perception.

## Artifact conventions

Source files live in a git-tracked directory.
All rendered output goes to a gitignored build artifact directory (e.g., `build/`, `dist/`, `_output/`).

Generate three output formats per source file (model-based tools differ, see [Model-based tools](#model-based-tools)):

1. SVG — primary output, optimized via svgo
2. PNG — accessory, rasterized via resvg for high-fidelity output
3. PDF — accessory, converted via rsvg-convert (librsvg) as vector output

The three-format convention ensures portability across web (SVG), documents and slides (PDF), and contexts requiring bitmap images (PNG).

## Post-processing pipeline

After compiling source to SVG, run the post-processing chain:

```bash
svgo input.svg -o optimized.svg
resvg optimized.svg output.png --width <target-width>
rsvg-convert --format pdf --output output.pdf optimized.svg
```

For batch processing, iterate over source files and preserve the filename stem across outputs.
Target width for resvg depends on context: 1200px for web and slides, 2400px for print, or use `--dpi 300` for DPI-based sizing.

## Iteration loop

For each refinement cycle:

1. **Compile** source to SVG using the appropriate toolchain (see dispatch table below, or load [references/toolchains.md](references/toolchains.md) for per-format details).

2. **Post-process** the SVG through the pipeline above.

3. **Inspect structurally** by reading the optimized SVG as text:
   - Element hierarchy, grouping (`<g>` elements), transforms
   - Coordinates, dimensions, viewBox geometry
   - Style attributes: fill, stroke, font-size, opacity, stroke-width
   - Text content and positioning, if the file has `<text>` elements; several routes, Typst's own SVG among them, draw labels as shapes (references/toolchains.md, "Text as letters or as shapes")
   - Path data for shape verification

4. **Inspect perceptually** by reading the PNG via multimodal vision:
   - Layout balance and whitespace distribution
   - Label legibility and overlap detection
   - Color contrast and discriminability
   - Visual hierarchy and emphasis
   - For scientific figures: evaluate against the `scientific-visualization` checklist

5. **Diagnose** by comparing structural and perceptual findings.
Structural inspection reveals what the SVG contains; perceptual inspection reveals how it reads visually.
Mismatches between intended structure and perceived result indicate refinement targets.

6. **Refine** by modifying the source file to address findings.
Prefer source-level changes over SVG post-processing hacks.

7. **Repeat** until the visualization meets quality criteria or the user approves.

### Feedback channel selection

| Concern | Channel | Rationale |
|---------|---------|-----------|
| Element overlap or collision | SVG text | Coordinate arithmetic is precise |
| Color values and consistency | SVG text | Exact hex/rgb values readable |
| Overall visual balance | Bitmap vision | Gestalt perception needed |
| Label readability at target size | Bitmap vision | Rendering-dependent |
| Font rendering quality | Bitmap vision | SVG text shows intent, bitmap shows result |
| Alignment precision | SVG text | Coordinate comparison |
| Accessibility (contrast, CVD) | Both | SVG for values, bitmap for perceptual verification |

### When to skip dual feedback

Not every iteration needs both channels.
Use SVG-only inspection for purely structural changes (repositioning elements, adjusting dimensions, fixing attribute values).
Use bitmap-only inspection when the source format compiles to raster directly (e.g., LaTeX to PDF to PNG without SVG intermediate, or the views of a model-based tool).
Use both channels when evaluating overall quality or when structural changes have perceptual consequences.

## Toolchain dispatch

| Source format | Extension | Compiler | SVG output |
|---|---|---|---|
| Typst / CeTZ | `.typ` | `typst compile --format svg` | Native |
| LaTeX / TikZ / PGF | `.tex` | `latexmk -pdf` then `pdf2svg` or `dvisvgm` | Via intermediate |
| D2 | `.d2` | `d2 --layout elk` | Native (default) |
| Mermaid | `.mmd` | `mmdc -i input.mmd -o output.svg` | Native |
| PlantUML | `.puml` | `plantuml -tsvg` | Native |
| Graphviz | `.gv`, `.dot` | `dot -Tsvg` | Native |
| Model-based (LikeC4) | `.c4`, `.likec4` | `likec4 validate`, then `likec4 export png` | None direct; one raster image per view |

For compilation flags, format-specific gotchas, and alternative output paths, load [references/toolchains.md](references/toolchains.md).

### Model-based tools

A model-based tool draws many views from one typed model, so the unit of compilation is the whole model rather than one file.

1. **Validate** the model as a whole, and stop on any error or warning.
2. **Export** one raster image per view into the build artifact directory; the SVG post-processing pipeline does not apply.
3. **Inspect perceptually**, view by view. A change to a shared element can alter views you did not mean to touch, so look at every view that shows it.
4. **Inspect structurally**, when needed, in the exported model data, or generate D2 or Mermaid copies and compile those. The copies are laid out by their own tool, so they show structure and labels, not the positions in the original view.

Generated copies are build output like the images: gitignored, and never edited.

## Scientific visualization integration

When the output serves a scientific purpose (data figures, experimental results, statistical plots), load `scientific-visualization/SKILL.md` and apply its design or review workflow.
The perceptual inspection step in the iteration loop is the integration point: evaluate the bitmap against the scientific-visualization checklist during step 4.

## See also

- `scientific-visualization` — perceptual design principles and review checklist
- `preferences-architecture-diagramming` — which format suits which diagram, and when architecture calls for a model-based tool
- `preferences-style-and-conventions` — general formatting and documentation standards
