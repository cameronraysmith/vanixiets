# Web interfaces and documents

Read this when choosing how an interface, a documentation site or a figure is made.
Nearly every role on this page is owned by another skill; the entries below are the ones this skill keeps.

| Role | Tool | State | Why | What would change it | Checked |
|---|---|---|---|---|---|
| A web interface | Pages driven by the server, with Datastar | Ready | The state lives in one place, the server, and the page shows it | A stated need that only a client-side application meets (`preferences-web-platform-foundations`) | 2026-12-26 |
| Datastar from Rust | the crate `datastar`, from the repository `datastar-rust` | Usable; tried | A thin layer over server-sent events | It is cheap to replace by a few functions of one's own | 2026-12-26 |
| Components with reactive markup | Datastar's Rocket, or Lit | Open | | | |
| A documentation site | mdBook | Ready | One program, written in Rust, with no build of a web application around the text | | 2026-12-26 |
| Formatting and linting of TypeScript and JavaScript | Biome | Ready; tried | One tool formats and lints, in place of ESLint with Prettier | | 2026-12-26 |

## Owned by other skills

| Role | Choice | Skill |
|---|---|---|
| Styles | CUBE CSS with Open Props | `preferences-hypermedia-development`, `04-css-architecture.md` |
| A client-side application, where one is needed | React with the TanStack libraries | `preferences-react-tanstack-ui-development` |
| Analysis of data in the browser | DuckDB WASM, the choice of that skill, not judged again here | `preferences-react-tanstack-ui-development` |
| Hosting | Cloudflare Workers for an application without state of its own; one instance on a host for a server that keeps state in its process | `preferences-web-application-deployment` |
| A single document, slides | An HTML document; Typst when the PDF is the product | `preferences-hypermedia-documents` |
| Equations in a page | MathML, converted when the page is built | `preferences-hypermedia-documents`, `03-document-composition.md` |
| Diagrams of an architecture | Views of one model, in LikeC4 | `preferences-architecture-diagramming` |
| Designed and mathematical figures; quick diagrams | Typst; Mermaid | `preferences-architecture-diagramming` |
