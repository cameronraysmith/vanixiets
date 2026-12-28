---
name: scientific-visualization
description: >
  Perceptually and cognitively grounded guidance for designing and reviewing
  scientific figures, tables, diagrams, and other visual displays of data.
  Synthesized from Ware (2020) Information Visualization 4th ed. and Schloss
  (2025) Annual Review of Vision Science. Use when creating new visualizations,
  choosing chart types, selecting color palettes, reviewing figure quality,
  auditing accessibility, or evaluating any scientific display for adherence to
  perception research best practices. Supports two modes: design (proactive
  guidance for new visualizations) and review (systematic audit of existing ones).
---

# Scientific data visualization

What makes a figure, table or diagram readable and honest.
Which tool draws it is decided in `preferences-architecture-diagramming`; how to compile it and look at the result is in `text-to-visual-iteration`.

## Limits

| What | Limit |
|---|---|
| Colors that stand for categories | At most about 10, fewer on varied backgrounds |
| Unfamiliar categories, colors or symbols to hold in memory at once | About 4; beyond that split into panels, separate in space or filter |
| Distance between elements that belong together | At most 5 degrees of visual angle, about 4.4 cm at a reading distance of 50 cm |
| Contrast of text with its background | At least 4.5:1, or 3:1 from 18 pt, or 14 pt bold (WCAG 2.2) |
| Contrast of a line, symbol or area that carries meaning with what adjoins it | At least 3:1 (WCAG 2.2), except for the colors of a ramp that shows a measurement, such as in a heat map |
| Readers who confuse red and green | About 8% of men and 0.4% of women of European descent |
| Time in which an outsider states the main message | About 10 seconds |

## Designing

1. Name the purpose (exploring, confirming, telling) and the one comparison the reader must make.
2. Give that comparison the most precise channel: position on a common scale, then length, angle or slope, area, lightness, hue.
3. Take a table where readers look up exact values or compare many dimensions, and a chart where they look for a pattern.
4. Compare conditions, groups or times in **small multiples on shared scales** by default.
   Another form, such as a few overlaid series for an exact comparison of pairs, has a stated reason.
5. Place what the reader should compare within one visual group, not in two.
6. Check against the rules below and the limits above.

## Rules

### Quantity

- Area only for rough comparisons; readers underestimate it, so say so or correct for it, for example with the value written beside it.
- Two quantities in one symbol: channels that are read apart, such as size and color, where each value matters; channels that merge, such as width and height, only for an overall impression.
- Never the volume of a 3-D shape for a quantity, and no 3-D effect that carries no information.
- Do not cut off an axis or stretch the proportions so that an effect looks larger or smaller than it is.
- More is darker, more opaque, larger, bolder or higher, unless a strong convention of the field says otherwise or the reader must find the low values; then the legend says so plainly.
- Show uncertainty where the data have it, in a form that is not misread: the width of a forecast cone is taken for the size of the storm, and blur for depth.

### Color

- **Never color alone for categories:** each category also has a shape, pattern, line style or label.
  A legend does not replace that, because it does not help a reader who cannot tell the colors apart.
  A ramp for ordered values needs no second cue if it follows the ramp rules below.
- **Categories:** hues that have a name, with their usual meaning where there is one (blue for water, red for heat).
  Where the concepts suggest no colors, choose the set as a whole so that no color fits two of them.
- **Ordered or continuous values:** one ramp whose lightness rises or falls steadily, never rainbow or jet, which invent edges and hide others.
  Where shape and reading off values both matter, a ramp that also turns through hues while its lightness rises (the viridis family).
- **Values around a midpoint:** white, gray or black at the midpoint, and equal steps of lightness on both sides.
- A ramp varies in lightness or between yellow and blue, so that it survives red-green blindness.
- Small symbols in vivid colors, large areas in pale ones, and a border where a symbol could match its background.

### Emphasis and clutter

- Data stand out; grid lines, frames and ticks are faint and only where they help to read or to group.
- One element stands out only if it alone has that feature, such as the only red point among gray ones, so highlight with the feature the figure uses least.
  Do not make the reader search for a combination, such as small and red among small blue and large red ones.
- Keep decoration only where it carries meaning; add emphasis (a color, an arrow, a note) for the main message.

### Labels

- Label directly where there is room; otherwise the legend has the order of the plot.
- Name every variable with its unit on axes, color bars and legends.
- A note stands beside what it describes, and a caption names things in the order in which they appear.
- Do not steer readers to a conclusion that the data do not support, and remember that they lack your knowledge of the subject.

### Tables

- Sort by what matters, not by name out of habit.
- Align numbers on the right or on the decimal point, text on the left; put units into the column header.
- Shading and bold only to follow a row or to mark a key value.

### Diagrams

- Position in a node-link diagram shows relations and not a quantity, except on a map.
- Shape, size and color of a node describe the thing; width, color and style of a line describe the relation.
- Direction is an arrow, or a line that tapers from the source; an undirected relation is an even line.
- Few crossings, and space between groups.

### A series of figures

- The same variable has the same color, shape and axis in the whole paper, talk or project.
- From one panel to the next change as little as possible in type, scale and color.
- An unusual encoding must be worth learning, and is explained.

## Before it is finished

- It is legible at the size at which it will be shown: column width, projector, poster, phone.
- It still works in grayscale, except that a ramp around a midpoint need not show there on which side a value lies.
- It has been checked with a simulator of color blindness, unless a ramp of the viridis family is its only color.
- It has an alternative text or a caption that says what it shows.
- Somebody who does not know the project can state its message within about 10 seconds; if not, change the emphasis.

## Reviewing a figure

Say what kind of figure it is, go through the limits and every rule that applies to that kind, and report each finding with its rule, a severity and a concrete repair.

- **Critical:** misrepresents the data or misleads, such as a rainbow ramp for continuous values, a cut axis that exaggerates, or a quantity as a 3-D volume.
- **Major:** hinders understanding or shuts readers out.
  Examples are more than 10 colors for categories, categories told apart by color alone, a ramp that color-blind readers cannot follow, a legend in another order than the plot, and grouping that works against the intended comparison.
- **Minor:** not the best, but understood, such as strong grid lines, needless decoration, or one variable shown differently within a series.
- **Advisory:** a departure that the field's convention or the audience may justify; name what it costs.

End with the number of findings by severity, the three changes that would help most, and an overall judgment.

---

The rules follow C. Ware, *Information Visualization* (4th ed.), K. B. Schloss, "Perceptual and Cognitive Foundations of Information Visualization", and, for small multiples and data-ink, E. R. Tufte, *The Visual Display of Quantitative Information*.
The figures on red-green blindness are from [Birch 2012](https://doi.org/10.1364/JOSAA.29.000313).
