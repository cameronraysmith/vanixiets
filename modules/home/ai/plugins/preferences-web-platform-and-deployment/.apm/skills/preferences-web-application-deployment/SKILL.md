---
name: preferences-web-application-deployment
description: Where a web application runs and how it gets there, covering Cloudflare Workers for stateless applications, a host for a server that keeps its state in one process, databases and migrations, separate staging and production, secrets and TanStack Start. Load when deploying web applications or configuring deployment pipelines.
---

# Web application deployment

## Where it runs

- **Stateless applications run on Cloudflare Workers**, static sites included.
  Start new projects on Workers and not on Pages, which has fewer of the platform's features.
- **Another platform** is right where a request needs more than five minutes of CPU time, native binaries that do not run in a Worker, or a guarantee about where data lies that Cloudflare does not give.
- **A server that keeps its state in one process** runs on a host (next section).

## Stateful single-process servers

Some servers keep their state in one process: an embedded database file on local disk, or long-lived server-sent event streams fed from in-process state.
A Worker does not fit them, because an isolate has no persistent local disk and can be evicted between requests.
Durable Objects hold state on the platform for applications written for Workers; a server written as one long-running process needs a virtual machine, a dedicated machine, or a container platform with persistent volumes.

- **Ship the server as an OCI image**, built in the repository that owns its code.
  Where that repository uses Nix, build the image with Nix (nixpkgs `dockerTools` or nix2container), so that it comes from the same locked inputs as the development build.
- **Keep the database file on a persistent volume**, never in an image layer, and back it up separately from the image.
- **Run one instance**, and on deploy stop the old one before the new one starts.
  Two instances, even for the length of a deploy, are safe only when both conditions hold:
  - the database supports several writing processes, and
  - every event stream is fed from a source all instances share, such as the stored event log or a message bus, rather than from state inside one process.
- **Let event streams through.**
  A reverse proxy in front must not buffer them, and its idle timeout must be longer than the heartbeat interval; see the `preferences-hypermedia-development` skill's `02-sse-patterns.md`.

Static assets and stateless parts of the same application can still be served from Cloudflare.

## Two sets of Cloudflare tools

Find out which one the project uses before writing configuration, because neither reads the other's file.

| | Newer | Older |
|---|---|---|
| Command | `cf` | `wrangler` |
| Configuration | `cloudflare.config.ts` | `wrangler.jsonc` or `wrangler.toml` |
| `@cloudflare/vite-plugin` | 2 | 1 |
| Staging and production | `--mode <name>` | `env` blocks and `--env <name>` |
| `d1 migrations apply` without a flag | **Changes the remote database** | Changes the local one |

Use `cf` for new projects, and leave an existing project with its tool until someone decides to move it (`cf migrate --dry-run` shows the changes).
`cf` needs Node.js: it does not load `cloudflare.config.ts` when it runs on Bun.

## Staging and production

**With `cf`**, the configuration is a function of the mode and has to return a different Worker name and different resources for each.
Nothing adds a suffix to the name, so a staging deploy under the same name replaces production.
Refuse a mode you do not know:

```ts
import { bindings, defineConfig } from "cf/config";

export default defineConfig(({ mode }) => {
  if (mode !== "production" && mode !== "staging" && mode !== "development") {
    throw new Error(`unknown mode: ${mode}`);
  }
  const production = mode === "production";
  return {
    worker: {
      name: production ? "my-app" : `my-app-${mode}`,
      entrypoint: "@tanstack/react-start/server-entry",
      compatibilityDate: "YYYY-MM-DD", // the day the project starts; raise it deliberately
      compatibilityFlags: ["nodejs_compat"],
      env: {
        API_URL: bindings.text(production ? "https://api.example.com" : "https://api.staging.example.com"),
      },
    },
  };
});
```

`vite build` without a mode builds for production.
Build with the mode and deploy what was built:

```bash
vite build --mode staging
cf deploy --prebuilt --dry-run   # read the bindings
cf deploy --prebuilt
```

A `--mode` given to the deploy as well must be the one of the build, or the deploy stops.

**With `wrangler`**, bindings and `vars` are not inherited: each `env` block repeats all of them, and one that is missing there is missing in the deployed Worker, with only a warning.
Without `--env`, the top level is deployed.
With version 1 of the Vite plugin the environment is chosen at build time, `CLOUDFLARE_ENV=production vite build`; set at `wrangler deploy`, the variable has no effect.

In both:

- The unnamed or default configuration never points at production data.
- `remote: true` on a binding makes local development read and write the real resource, so it names a development or staging resource.
- Production is deployed from CI, by an effect of the project's Nix CI service where it has one (`preferences-nix-ci-cd-integration`), otherwise from its workflow runner, and not from a laptop.

## Databases

- **On Workers, prefer D1**, up to its limit of 10 GB for one database.
- **PostgreSQL** where its types, its planner or an existing database are needed.
  Connect through Hyperdrive, which pools the connections, and give it the provider's direct connection string and not that of the provider's own pooler.
- Each table's one Arrow schema stays the authority for its columns (`preferences-data-modeling`), and a check compares the Drizzle schema with it.
- `drizzle-kit generate` writes the migrations, and one tool applies them.
  Drizzle's own runner and `d1 migrations apply` keep separate lists of what has been applied, so using both applies a migration twice.
- `d1 execute --file` records nothing in either list; do not apply migrations with it.
- **Name the environment in every migration command**, because staging and production are both remote:

  ```bash
  wrangler d1 migrations apply <binding> --env staging --remote
  cf d1 migrations apply <id of the staging database> --mode staging
  ```

  Without `--env`, `wrangler` takes the database of the top level.
  Neither the missing name nor the target is questioned where no terminal is attached, as in CI or when an agent runs the command: the confirmation is skipped there.
  List what is pending first, with `migrations list` and the same arguments.
- Apply migrations to staging first.
  D1 can be restored to any minute of the last 30 days (7 on the free plan), which also takes back every write since then.
- `preferences-schema-versioning` has the order of steps while an old version still runs.

## Secrets

- A secret is never in the configuration file and never in a `VITE_` variable, which is built into the code for the browser.
- Each environment has values of its own, uploaded from the sops file (`preferences-secrets`).
  Pipe a value in through standard input, `wrangler secret put <NAME> --env <env>` or `cf workers secrets update <NAME> --worker <worker> --type secret_text`; it never stands on the command line.
- `.dev.vars` holds development values only and is ignored by git.

## TanStack Start on Workers

```ts
import { cloudflare } from "@cloudflare/vite-plugin";
import { tanstackStart } from "@tanstack/react-start/plugin/vite";
import tailwindcss from "@tailwindcss/vite";
import viteReact from "@vitejs/plugin-react";
import { defineConfig } from "vite";

export default defineConfig({
  plugins: [cloudflare(), tailwindcss(), tanstackStart(), viteReact()],
});
```

- `viteReact()` comes after `tanstackStart()`.
- Version 1 of the plugin needs `cloudflare({ viteEnvironment: { name: "ssr" } })`.
- **Leave out the single-page fallback** (`not_found_handling: "single-page-application"`) for an application rendered on the server.
  Browser navigation then gets `index.html` and never reaches the Worker.
  It belongs to an SPA without server rendering.
- With that fallback in an SPA, a navigation to an API or login callback path also gets `index.html`; list such paths in `run_worker_first`.

## Telemetry

Turn on the Worker's observability setting.
Where the project has an OpenTelemetry store of its own, also export logs and traces there, through a destination defined in the Cloudflare dashboard and named in the configuration.
