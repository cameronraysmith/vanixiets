---
name: preferences-web-platform-foundations
description: How to choose between server-driven hypermedia, a standalone document and a client-driven SPA, what needs JavaScript and what HTML and CSS already do, and the 15 web platform properties the other web skills judge designs by. Load when making web architecture decisions, evaluating framework choices, or reasoning about progressive enhancement.
---

# Web platform foundations

## Paradigm routing

Where the state lives decides.

| Paradigm | Choose it when | Skill |
|---|---|---|
| **Hypermedia**, server-driven, with Datastar. The default for new projects | The server is the authority for the state, and an interaction may wait for a round trip | `preferences-hypermedia-development` |
| **Standalone document** | The content is complete when it is written: documentation, slides, a visualization | `preferences-hypermedia-documents` |
| **SPA**, client-driven | It must work offline, react faster than a round trip, or hold complex state in the client (video editor, CAD, shared canvas), or an existing React code base makes a move impractical | `preferences-react-tanstack-ui-development` |

**Do not mix hypermedia and SPA in one application**, such as React with Datastar: two mechanisms then change the same page.
Where a project needs both, the SPA gets a route prefix with an entry point of its own, or an iframe, and shares no reactive state with the rest.

## Capability ladder

Ask in this order, and stop where the need is met: HTML, then HTML with CSS, then web components, then the JS irreducible set.
The test before writing JavaScript: is the behaviour a function of the document's state and CSS selectors alone?
Then HTML and CSS do it.

### Web components

`class extends HTMLElement` provides encapsulation, lifecycle callbacks, attribute observation, Shadow DOM (optional), and the Custom Elements registry.
Web components are the platform's native abstraction boundary: they define new HTML elements with custom behavior while participating in the standard DOM lifecycle.

Component libraries build on custom elements.
Lit, one example, adds a reactive property system and declarative templates written as tagged template literals.
When a reactive property changes, Lit updates only the template expressions whose values changed; it does not build a virtual tree and diff it against the DOM.

Start with plain custom elements; the `preferences-hypermedia-development` skill's `05-web-components.md` gives the test for adding a library (section "When to add a component library such as Lit").

### The JS irreducible set

- Drawing: Canvas 2D, WebGL, WebGPU
- Network: fetch, Server-Sent Events, WebSocket
- Creating DOM nodes from data
- System interfaces: clipboard, files, audio, media capture
- Keyboard control beyond Tab and Enter
- Starting a view transition within a page, and scrolling from code
- Workers and shared memory

An accessible widget can need script where its looks do not: tabs or a menu built from CSS alone lack the arrow keys and the announced state that their ARIA roles promise.

## What browsers support

A model's memory of browser support is usually too old.
Look the feature up in the Baseline data:

```bash
curl -sL https://unpkg.com/web-features/data.json |
  jq '.features["anchor-positioning", "if"].status | {baseline, support}'
```

`"high"` is widely available and `"low"` newly available in all major browsers; `false` is missing in at least one.

- `"high"` needs no fallback.
- `"low"` needs one where people with older browsers must be able to use the page.
- `false` is only ever an enhancement, and the page without it is tested.

Reached Baseline only recently (web-features 3.51): anchor positioning, scroll-driven animations, and view transitions between documents.
Still missing in some browsers there: `@container scroll-state()`, `::scroll-marker` and `::scroll-button`, and CSS `if()`.

## Web platform properties

The other web skills judge a design by these 15 names.
When a design gives one up, say which and for what.

- **Survives failure, age and missing capability:** fault-tolerant, backwards-compatible, progressively enhanceable, layered with independent failure modes.
- **Can be found and published by anyone:** addressable, linkable, decentralized, composable across origins, inspectable.
- **Adapts to its reader:** late-binding, user-sovereign, media-independent, content-negotiable.
- **Scales by its protocol:** stateless at the protocol level, cacheable.

An SPA gives up progressive enhancement, independent failure of the layers, inspectability and media independence.
