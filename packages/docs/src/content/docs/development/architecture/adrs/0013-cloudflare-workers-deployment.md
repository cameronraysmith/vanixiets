---
title: "ADR-0013: Cloudflare Workers deployment"
---

## Status

Accepted

## Context

Deploying Astro-based documentation sites requires choosing a hosting platform:

**Static hosts:**
- **Netlify** - automatic builds, edge network, generous free tier
- **Vercel** - Next.js-optimized, excellent DX, good free tier
- **Cloudflare Pages** - fast, global CDN, unlimited bandwidth
- **GitHub Pages** - free, simple, limited features

**Serverless platforms:**
- **Cloudflare Workers** - edge computing, global distribution, SSR support
- **AWS Lambda + CloudFront** - full AWS integration, more complex
- **Netlify Functions** - integrated with Netlify, limited execution time

**Considerations:**
- SSR capabilities (dynamic content generation)
- Global distribution (edge locations)
- Cost structure (bandwidth, compute, requests)
- Developer experience (deployment workflow)
- Vendor lock-in

## Decision

Deploy to **Cloudflare Workers** using the Astro Cloudflare adapter.

## Build Process

1. Astro prerenders every page
2. The Cloudflare adapter, through `@cloudflare/vite-plugin`, writes Build Output to `.cloudflare/output/v1/`: the static assets and the Worker settings, with no Worker script
3. `deploy-docs` deploys the assets with the Cloudflare CLI, `cf`, as an assets-only Worker

## Configuration

**cloudflare.config.ts:**
- Worker name and custom domain
- Compatibility settings

`deploy-docs` writes its own `cloudflare.config.ts` from the build's Worker settings, after checking that they name the same Worker and domain and bind nothing but the static assets.

**astro.config.ts:**
- Cloudflare adapter configuration
- Sessions off, so the adapter binds no KV namespace
- Image service mode (`passthrough` - no Cloudflare Image Resizing needed)
- Platform proxy settings (disabled during tests)

## Previews

Each pull request gets a Cloudflare Preview, `pr-<number>`, deployed with `cf previews deploy` from the assets nixbot built for it. A pull request from a fork is previewed once a maintainer labels it, so a Preview can hold an outside contributor's build. `deploy-docs` therefore takes only the static assets and the shape-checked compatibility settings from that build and writes the rest of the config itself.

`cf previews deploy` creates a Preview with the Worker's Previews base configuration applied and has no option to leave it out. That base configuration, set in the dashboard or with `wrangler preview base-config`, holds shared Preview secrets and bindings. The `infra-docs` Worker's Previews base configuration stays unset: if it were set, every Preview of a labelled outside pull request would receive it. `deploy-docs` reads it before each Preview and refuses to deploy while it holds anything, or when it cannot be read.

`cf previews deploy` also records no tag or message on a Preview, so a Preview's version is not annotated with its commit or deployer; for a pull request's Preview, the `docs-preview` check run on the pull request's head commit names the commit instead. Production deploys keep their message.

## Rationale

**Positive:**
- **Global edge deployment** - Workers run in 200+ locations worldwide
- **SSR capabilities** - can generate dynamic content if needed in future
- **Cost-effective** - free tier: 100k requests/day, paid tier very reasonable
- **Fast cold starts** - Workers start in <1ms
- **Programmatic deployment** - `cf` deploys a built directory of assets from CI
- **No server management** - fully managed platform
- **Unlimited bandwidth** - no egress charges
- **Native HTTPS** - automatic SSL certificates

**Negative:**
- Vendor lock-in to Cloudflare
- Worker runtime limitations (no Node.js APIs, some packages incompatible)
- 1MB script size limit (rarely hit with Astro)
- Debugging is harder than traditional servers

**Neutral:**
- Need to manage Cloudflare credentials
- Custom domains require DNS configuration

## Trade-offs

### vs Cloudflare Pages

**Workers advantages:**
- More control over Worker script
- Direct integration with other Cloudflare services
- Better for programmatic deployment (`cf` in CI/CD)

**Pages advantages:**
- Simpler deployment (git push)
- Built-in preview deployments
- Simpler configuration

**Decision:** Workers chosen for flexibility and CI/CD integration.

### vs Vercel

**Workers advantages:**
- More cost-effective at scale
- Global edge network (Vercel's edge is more limited)
- No vendor lock-in to Next.js ecosystem

**Vercel advantages:**
- Better DX for Next.js projects
- Automatic preview deployments
- Better analytics and monitoring

**Decision:** Workers chosen for cost and edge distribution.

### vs Static-only (Netlify/GitHub Pages)

**Workers advantages:**
- SSR capability available (future-proof)
- More flexible routing
- Can add dynamic features without migration

**Static advantages:**
- Simpler deployment
- No runtime costs
- Easier to debug

**Decision:** Workers chosen for SSR capability even though currently serving static content.

## Consequences

**For developers:**
- Use `astro dev` for local development and `astro preview` to serve the build in the Workers runtime
- Can test Worker-specific features locally
- `cf` runs under Node.js; it refuses to load `cloudflare.config.ts` under Bun

**For users:**
- Fast page loads globally
- Minimal latency regardless of location

**For operations:**
- Need Cloudflare account and API tokens
- Environment variables managed via SOPS
- Can configure custom domains via Cloudflare DNS

**For template users:**
- Must set up Cloudflare account
- Can easily switch to different adapter (Netlify, Vercel, Node) if preferred
- Configuration in `cloudflare.config.ts` needs customization
