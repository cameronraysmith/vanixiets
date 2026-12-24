---
name: preferences-react-tanstack-ui-development
description: Which libraries and tools a React interface uses and where each one stops, covering the TanStack libraries, tRPC, Zustand, shadcn/ui, Biome, Vite and Effect, access checks in TanStack Start, and analysis in the browser with DuckDB WASM. Load when working with React components or TanStack libraries.
---

# React / TanStack UI development

React is the choice for an SPA, not the default for a new web interface; `preferences-web-platform-foundations` has that decision.

## Which library for what

| Need | Use |
|---|---|
| Routes, search parameters, loading data for a route | TanStack Router, with the search parameters validated by a schema |
| Data that comes from the server | TanStack Query, never copied into a client store |
| Typed calls to a TypeScript server | tRPC, or the server functions of TanStack Start |
| Forms | TanStack Form, with a Zod schema passed straight to `validators` and no adapter package |
| Simple state of the interface | Zustand |
| State of the interface with fine-grained subscriptions | TanStack Store |
| Several live views of the same collection, or collaboration | TanStack DB |
| Components | shadcn/ui on Radix, copied into the project and changed there; variants with `class-variance-authority` |
| Styles | Tailwind CSS 4 with its Vite plugin |

- State that can be computed from server data is computed, not stored.
- Data for a route comes from its loader, not down through a context.
- A component subscribes to the value it shows, `useStore((s) => s.value)`, not to the whole store.
- A form shows all its errors at once.
- States that exclude each other are one tagged union, not several booleans (`preferences-algebraic-data-types`).

**TanStack DB:** a condition is written with its functions, `where(({ todo }) => eq(todo.completed, false))`.
The callback describes the query and does not run for each row, so `!todo.completed` or `===` is wrong there.

**Effect** in the interface is for what Query and tRPC do not cover: effects that depend on each other, with retries, fallbacks or controlled concurrency.
Retry a call that writes only if the server recognizes the repetition; `preferences-distributed-systems` has idempotency keys.
`preferences-typescript-nodejs-development` has the conventions for Effect.

## TanStack Start

- **A guard in `beforeLoad` protects the view, not the data.**
  A server function or tRPC procedure can be called without its route, so each one that reads or writes private data checks who the caller is and that this record is theirs to read or change.
- **Every server function validates its input** with `.validator(schema)`; the types of the caller prove nothing at run time.
- A project with its own `src/start.ts` has to add `createCsrfMiddleware` there; without that file it is active by default.
- Server functions come from `@tanstack/react-start`, in the form `createServerFn({ method }).validator(...).handler(...)`, and a component calls them through `useServerFn` and a query.
- A variable with the `VITE_` prefix is built into the code for the browser, so it never holds a secret.
- `suppressHydrationWarning` is for a difference that is intended, such as a time of day; any other difference between server and client is a fault to repair.

`preferences-web-application-deployment` has the Vite configuration for Cloudflare, environments and databases.

## Tools

- **Vite 8 or later**, which bundles with Rolldown; the `rolldown-vite` package and its alias are obsolete.
- **Biome** formats and lints, instead of ESLint with Prettier.
- **Bun** installs packages and runs scripts; use **pnpm** where a package does not work with Bun, or where strict isolation or many peer dependencies call for it.
  One project has one lock file, `bun.lock` or `pnpm-lock.yaml`, and it is committed.

## Analysis in the browser with DuckDB WASM

For a tool in which people explore data on their own device, SQLRooms composes a Zustand store from slices, one for each feature.

- Queries, their results and their errors stay in those slices; the rest of the application follows the table above.
- Persist only configuration, with `persistSliceConfigs` and a schema for each slice, and never results or credentials.
- A data source of type `url` is downloaded whole.
  To read only the needed parts of a large Parquet file, query it with `read_parquet('https://…')`.
- The bucket's CORS rules must allow the application's origin, `GET`, `HEAD` and the `Range` header.
- Everything in the browser is visible to its user, so data is public or reached through short-lived signed URLs, not with a key in the code.
