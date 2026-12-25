# Presentations

A deck is an HTML document whose sections are slides.
The slides snap while scrolling, every slide has a URL, and printing gives a PDF.
It replaces reveal.js and Slidev where no plugins are needed.

```html
<main>
  <section class="slide" id="title" data-layout="title">
    <h1>Heat in thin plates</h1>
  </section>
  <section class="slide" id="setup" data-layout="two-column">
    <div><h2>Setup</h2><p>…</p></div>
    <figure><img src="assets/setup.svg" alt="A plate heated at its left edge"></figure>
  </section>
  <section class="slide" id="derivation" data-supplementary>…</section>
</main>
<script type="module" src="scripts/navigation.js"></script>
```

Layouts are variants of the block, chosen with `data-layout`: `title`, `content`, `two-column`, `focus`, `code`, `diagram`.
Slides after the end carry `data-supplementary` and are reached by links from the main ones.

## Styles

The tokens and the layer order come from the `preferences-hypermedia-development` skill's `04-css-architecture.md`.

```css
@layer blocks {
  .slide {
    min-block-size: 100dvh;
    display: grid;
    place-content: center;
    gap: var(--size-3);
    padding: var(--size-5);
  }
}

@layer exceptions {
  .slide[data-layout="title"] { text-align: center; }
  .slide[data-layout="content"] { align-content: start; }
  .slide[data-layout="two-column"] { grid-template-columns: 1fr 1fr; align-items: center; }
  .slide[data-layout="focus"] {
    background: var(--color-accent);
    color: var(--color-surface);
    font-size: var(--font-size-fluid-3);
    text-align: center;
  }
  .slide[data-layout="code"] { font-family: var(--font-mono); align-content: start; }
  .slide[data-layout="diagram"] :is(img, svg) { max-inline-size: 100%; max-block-size: 80dvh; }
}

@media screen {
  main {
    block-size: 100dvh;
    overflow-y: auto;
    scroll-snap-type: y mandatory;
  }
  .slide { scroll-snap-align: start; }

  @supports (container-type: scroll-state) {
    .slide { container-type: scroll-state; }
    .slide > * { opacity: 0.3; }
    @container scroll-state(snapped: block) {
      .slide > * { opacity: 1; }
    }
  }
}

@media print {
  .slide { min-block-size: auto; break-after: page; break-inside: avoid; }
  .notes, .notes-toggle, [popover] { display: none; }
}
```

- `main` needs its own height, or it does not scroll and nothing snaps.
- With `mandatory`, content taller than the screen is hard to reach: split the slide, or use `proximity`.
- **Dimming stands inside `@supports` and `@media screen`.**
  Outside them, the slides stay dim in browsers without scroll-state queries, and in the PDF.
- The query styles the slide's children, because a container cannot query itself.
  `block` belongs to vertical snapping, and `inline` to horizontal.

## Keys

Scrolling, touch and links work without script; the arrow keys need it.

```js
const slides = [...document.querySelectorAll('.slide')];
let current = 0;

// Scrolling, touch and links change the slide too, so the position is observed.
const seen = new IntersectionObserver((entries) => {
  for (const { isIntersecting, target } of entries) {
    if (!isIntersecting) continue;
    current = slides.indexOf(target);
    history.replaceState(null, '', `#${target.id}`);
  }
}, { threshold: 0.6 });
for (const slide of slides) seen.observe(slide);

const steps = { ArrowRight: 1, PageDown: 1, ArrowLeft: -1, PageUp: -1 };
document.addEventListener('keydown', (e) => {
  const step = steps[e.key];
  if (!step || e.altKey || e.ctrlKey || e.metaKey) return;
  if (e.target.closest('input, textarea, select, [contenteditable], [popover]')) return;
  e.preventDefault();
  slides[current + step]?.scrollIntoView();
});
```

- Presenter remotes send Page Up and Page Down.
- Leave the space bar alone: it presses the button that has the focus.
- Buttons drawn by the browser, `main::scroll-button(down)` and `(up)`, and the dots of `::scroll-marker` are an addition where they exist, not the only way to move.

## Steps within a slide

```css
@media screen {
  .stepping .step:not(.shown) { visibility: hidden; }
}
```

The script sets `stepping` on the root element, and adds `shown` to one step at each key press before it moves to the next slide.
Because the script sets the class that hides, all steps are visible without it, and in print.
`@starting-style` does not do this: it applies when an element first appears, not when a slide becomes the current one.

## Notes

Notes in a `popover`, opened by a `<button class="notes-toggle" popovertarget="…">`, appear on the projected screen when they are opened, and they are in the file that you hand out.
For private notes, keep them in a separate file, or remove them before publishing.

## Print

Print to PDF from the browser, and look at every page before sending it: a slide that is taller than the paper continues on a second page.
