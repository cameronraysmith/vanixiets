# CSS architecture

One architecture serves server-rendered applications and standalone documents: Open Props for design tokens, CUBE CSS for organization, cascade layers for order.
It needs no build step.
A project that already uses Tailwind or another system keeps it.

## Layers

```css
/* main.css */
@layer openprops, normalize, theme, compositions, blocks, utilities, exceptions;

@import "./vendor/open-props.min.css" layer(openprops);
@import "./normalize.css" layer(normalize);
@import "./theme.css" layer(theme);
@import "./compositions.css" layer(compositions);
@import "./blocks.css" layer(blocks);
@import "./utilities.css" layer(utilities);
@import "./exceptions.css" layer(exceptions);
```

| Layer | Holds |
|---|---|
| `openprops` | The tokens |
| `normalize` | The reset |
| `theme` | Semantic tokens, made from the primitive ones |
| `compositions` | Layout only: no colour, font or border |
| `blocks` | Things with a name, such as `.card` or `.slide`; small, because the layers before it have done most of the work |
| `utilities` | One property for each class, taken from a token |
| `exceptions` | States and variants, selected by `data-*` attributes |

A project that names the last three `components, utilities, app` has the same order; keep its names.

- **The layer is assigned at the import**, so a component's file contains only its rules.
- `@import` works only at the top of a stylesheet, after the `@layer` statement.
  Inside a `@layer { }` block the browser ignores it, and the tokens are missing.
- **CSS outside every layer beats all layers**, whatever its specificity, so import third-party CSS into a layer too.
- `!important` reverses the order: in an early layer it beats a later one.

## Classes

- A variant is a data attribute, not another class: `<article class="card" data-state="reversed">` and `.card[data-state="reversed"]`.
  If a variant can no longer be recognized as the same thing, make a new block.
- In long class lists, group block, compositions and utilities with brackets: `class="[ card ] [ stack ] [ text-2 ]"`.
- A copied component, for example from Open Props UI, belongs to the project: rename its classes, move it into `blocks`, and keep its licence notice.

## Tokens

Use Open Props 1.x; version 2 is in beta.
Take the file `open-props.min.css` from the npm package into the project, or load a pinned version from a CDN: `https://unpkg.com/open-props@1.7.23/open-props.min.css`.
The package's short paths, such as `open-props/style`, resolve only in a bundler.

- **Components use semantic tokens only.**
  `theme` maps them, and a new brand colour then changes one file.
  Links, the focus ring and text on the accent colour need tokens of their own too.
- `--size-*` is for spacing and `--font-size-*` for text; both have fluid variants (`--size-fluid-3`, `--font-size-fluid-3`).
- `--size-000` and `--size-00` are negative.
- The colours of version 1 are hexadecimal values, not OKLCH, so the same step of two hues does not have the same lightness; check contrast.
  Write your own colours in `oklch()`.

```css
/* theme.css */
:root {
  color-scheme: light dark;
  --color-text: light-dark(var(--gray-9), var(--gray-1));
  --color-surface: light-dark(var(--gray-0), var(--gray-9));
  --color-accent: light-dark(var(--blue-7), var(--blue-4));
  --color-muted: light-dark(var(--gray-6), var(--gray-5));
}
:root[data-theme="light"] { color-scheme: light; }
:root[data-theme="dark"] { color-scheme: dark; }

body { background: var(--color-surface); color: var(--color-text); }
```

- `light-dark()` follows `color-scheme`, so a manual switch only sets `data-theme` on the root element.
  Let the server render that attribute from the stored choice, or the page flashes in the wrong theme.
- `light-dark()` takes colours only; for a shadow or an image, switch a token instead.
- `@media (prefers-color-scheme: dark)` follows the system and not the switch, so do not mix the two.

## Compositions

The layout classes follow [Every Layout](https://every-layout.dev), and adapt to the space they are in without media queries.
Each has custom properties for one instance, set as `style="--stack-space: var(--size-5)"`:

| Class | Does | Properties and defaults |
|---|---|---|
| `.stack` | Vertical space between siblings | `--stack-space` `var(--size-3)` |
| `.box` | Padding and border | `--box-padding` `var(--size-3)`, `--box-border` `0` |
| `.center` | Centred column with a maximum width | `--center-max` `var(--size-content-3)`, `--center-gutters` `var(--size-3)` |
| `.cluster` | Items in a row that wraps | `--cluster-space` `var(--size-3)`, `--cluster-justify` `flex-start`, `--cluster-align` `center` |
| `.sidebar` | A fixed and a flexible side | `--sidebar-width` `20rem`, `--sidebar-gap` `var(--size-3)`, `--sidebar-content-min` `50%` |
| `.switcher` | A row that becomes a column below a width | `--switcher-threshold` `30rem`, `--switcher-gap` `var(--size-3)` |
| `.cover` | One element, marked `.cover-centered`, centred in a full height | `--cover-min-height` `100dvh`, `--cover-padding` and `--cover-space` `var(--size-3)` |
| `.grid` | As many columns as fit | `--grid-min` `250px`, `--grid-gap` `var(--size-3)` |

```css
/* compositions.css */
.stack { display: flex; flex-direction: column; }
.stack > * + * { margin-block-start: var(--stack-space, var(--size-3)); }

.sidebar { display: flex; flex-wrap: wrap; gap: var(--sidebar-gap, var(--size-3)); }
.sidebar > :first-child { flex: 1 1 var(--sidebar-width, 20rem); }
.sidebar > :last-child { flex: 999 1 0; min-inline-size: var(--sidebar-content-min, 50%); }

.switcher { display: flex; flex-wrap: wrap; gap: var(--switcher-gap, var(--size-3)); }
.switcher > * { flex: 1 1 calc((var(--switcher-threshold, 30rem) - 100%) * 999); }

.grid {
  display: grid;
  gap: var(--grid-gap, var(--size-3));
  grid-template-columns: repeat(auto-fill, minmax(min(var(--grid-min, 250px), 100%), 1fr));
}
```

A custom property is inherited, so `--stack-space` set on one stack also reaches the stacks inside it; set it again there.

## Components and size

- A component that adapts to its place uses a container query, not a media query.
  An element cannot query itself: `container-type` goes on its parent.
- Classes do not reach into a shadow tree, and tokens do; `05-web-components.md`, "Light DOM", says when that matters.
- In light DOM nothing separates the component's class names from the page's, and `<slot>` projects no content.
- When the server morphs the page, a class or attribute that a script set is lost: set it from a signal, with `data-class` or `data-attr`.
  For an element whose content a library draws, `03-datastar.md`, "Morph control", has the attribute that protects it.

## Older browsers

Look a feature up as `preferences-web-platform-foundations`, "What browsers support", describes.
Add PostCSS with `postcss-preset-env` only when the project must support browsers that lack a feature it uses, and set its `browserslist` to those browsers.
