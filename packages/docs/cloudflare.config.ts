import { defineConfig } from "cf/config";

// The Worker name and custom domain are repeated in modules/apps/docs/deploy.sh,
// which deploys the built assets with a config of its own.
export default defineConfig({
  worker: {
    name: "infra-docs",
    compatibilityDate: "2026-08-04",
    compatibilityFlags: ["nodejs_compat", "global_fetch_strictly_public"],
    observability: { enabled: true },
    workersDev: false,
    previewUrls: true,
    domains: ["infra.cameronraysmith.net"],
  },
});
