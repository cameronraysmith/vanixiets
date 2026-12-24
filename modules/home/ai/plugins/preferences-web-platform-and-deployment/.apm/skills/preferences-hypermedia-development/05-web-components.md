# Web components for hypermedia applications

A custom element is for what HTML from the server cannot draw: a canvas, WebGPU, or a library that manages its own DOM, such as a chart, an editor or a map.
Attributes carry data in, events carry it out, and the server's HTML does not touch what is inside.
Where the server can render the thing itself, or a native element does it, no component is needed.

## Which kind of component

| The component | Write it as |
|---|---|
| Wraps a canvas, WebGPU or a library that draws for itself | **A plain custom element.** It needs the least script and no dependency |
| Has reactive markup of its own, such as parts that appear, change and react to local state | **Rocket**, Datastar's component interface, from Datastar 1.0.5 on |
| Stands in a project that already uses Lit | Lit, as the project does it; see the note below |

## Three traps

1. **Set up in `connectedCallback`, every time.**
   Removal tears the chart down, and moving an element is a removal and an insertion.
   An element that sets itself up only the first time is dead after a move.
2. **The server writes `data-ignore-morph` on a plain element, each time it sends it.**
   Datastar leaves the element alone only when the old and the new one both carry the attribute; otherwise it empties the element when new HTML arrives, and nothing reports an error.
   The element's other attributes are then left alone too, so new data arrives through signals and `data-attr`, not through attributes in later HTML.
   HTML that omits the element still removes it.
3. **Compare before writing a signal back.**
   When the page sets an attribute, the library often reports that change as if the user had made it.
   Sent back unchecked, it writes the signal, which sets the attribute, which reports again.
   At best the signal is written once too often; where nothing else stops the round, the page freezes.

## A plain element around a chart

ECharts here; another library differs in the calls, not in the shape.

```js
import * as echarts from './vendor/echarts.esm.min.js';

class ChartView extends HTMLElement {
  static observedAttributes = ['option', 'range'];
  #chart;
  #resize;

  // Runs at every insertion, so an element that was moved gets a new chart.
  connectedCallback() {
    const box = document.createElement('div');
    box.style.height = '100%';
    this.replaceChildren(box);
    this.#chart = echarts.init(box);
    this.#chart.on('datazoom', () => this.#report());
    this.#resize = new ResizeObserver(() => this.#chart.resize());
    this.#resize.observe(this);
    this.#draw();
  }

  disconnectedCallback() {
    this.#resize.disconnect();
    this.#chart.dispose();
    this.#chart = undefined;
  }

  // With this method, moveBefore() keeps the chart instead of calling the two above.
  connectedMoveCallback() {}

  attributeChangedCallback(name, before, now) {
    if (!this.#chart || before === now) return;
    if (name === 'option') this.#draw();
    else this.#zoom();
  }

  #draw() {
    const option = this.getAttribute('option');
    if (!option) return;
    this.#chart.setOption(JSON.parse(option), { notMerge: true });
    this.#zoom();
  }

  #range() {
    const zoom = this.#chart.getOption().dataZoom?.[0];
    return zoom && JSON.stringify([Math.round(zoom.start), Math.round(zoom.end)]);
  }

  #zoom() {
    const range = this.getAttribute('range');
    if (!range || range === this.#range()) return;
    const [start, end] = JSON.parse(range);
    this.#chart.dispatchAction({ type: 'dataZoom', start, end });
  }

  // The attribute already has this range when the page itself set it:
  // sending it back would write the signal again, without end.
  #report() {
    const range = this.#range();
    if (!range || range === this.getAttribute('range')) return;
    this.dispatchEvent(new CustomEvent('chart-zoom', { detail: JSON.parse(range) }));
  }
}

customElements.define('chart-view', ChartView);
```

```html
<chart-view
  id="sales"
  data-ignore-morph
  data-attr:option="JSON.stringify($option)"
  data-attr:range="JSON.stringify($range)"
  data-on:chart-zoom="$range = evt.detail"
></chart-view>
```

```css
chart-view { display: block; height: 20rem; }
```

- Without a height and `display: block`, the chart has no size.
- The `ResizeObserver` also draws a chart whose parent was hidden when it was inserted.
- `option` is the whole configuration, so `notMerge` removes what a new one leaves out, and the zoom is applied again.
- Anything the server put inside the element is a fallback, which the chart replaces.
- Everything started in `connectedCallback` is stopped in `disconnectedCallback`: the library's instance, observers, listeners on `window`, timers, animation frames, workers, a GPU device.
- A request started by the element is aborted on removal, and an answer that has been overtaken by a newer request is dropped.

An event is named for the component and what happened, such as `chart-zoom`, so that it does not collide with a native event.
It needs `bubbles: true` only where an ancestor listens, and `composed: true` only to leave a shadow tree.

## Rocket

Rocket is in beta, and its documentation says that its interface may change, so pin the Datastar version and read the release notes before raising it.
The [reference](https://data-star.dev/reference/rocket) has the interface; what is easily missed:

- `datastar-rocket.js` contains Datastar and replaces `datastar.js`; do not load both.
  It is about twice the size, on every page that loads it.
- Take the file and its `datastar-rocket.d.ts` from the release's `bundles` directory.
  The npm package is older than Rocket.
- A component renders into a shadow tree unless it says `mode: 'light'`, which it needs for the page's classes to apply inside.
- For content that the component owns, set `ignoredByMorph`: `'children'` still accepts new attributes from the server, `true` does not.
  A Rocket component then needs no `data-ignore-morph`.
- A boolean property follows HTML: the attribute's presence means true, even as `open="false"`.

## Lit, where a project already has it

Do not add Lit to a new project, and do not rewrite a working component only to be rid of it.
The three traps apply as they do to a plain element.
`firstUpdated` runs once in an element's life, so set up there and again when it returns:

```js
firstUpdated() { this.setUp(); }
connectedCallback() { super.connectedCallback(); if (this.hasUpdated) this.setUp(); }
disconnectedCallback() { super.disconnectedCallback(); this.tearDown(); }
```

Lit renders into a shadow tree; `createRenderRoot() { return this; }` keeps the content in the light DOM.

## Light DOM

Selectors match within one tree, so the page's classes, utilities and cascade layers do not reach into a shadow tree.
Design tokens do, because custom properties are inherited through the host.
Prefer light DOM where shared classes style the content; a component that needs only tokens and brings its own styles can use either.

## htmx and Turbo

- **htmx:** `hx-preserve` on the element, which must have the same `id` in the page and in the response.
- **Turbo:** `data-turbo-permanent`, also with a stable `id`.

## Testing

Test in a real browser, for example headless Chromium with Playwright, since the traps show only with real insertion, real morphing and real events:

- A signal changes, and the chart shows it.
- The user acts on the chart, and the signal has the new value once.
- The server replaces the surrounding section, and the chart is still the same one.
- The element is moved with `append()` to another parent, and still reacts to a signal.
- The element is removed, and the library's instance is gone.

Look at the drawing, not at a status the component reports about itself.
