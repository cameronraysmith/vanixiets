// Runs omp's own fastembedRuntimeInstallPlan and writeRuntimeManifest from
// the omp source tree given as argv[2], and writes the runtime directory key
// to argv[3] and the runtime package.json, as omp writes it, under argv[4].
// The two workspace packages those modules import for unrelated work are
// stubbed: pi-utils' runtime helpers (the plan reads none of them) and its
// environment, empty so the plan sets the install's environment the same
// way on every run (writeRuntimeManifest does not write it), and
// pi-natives' file lock (writeRuntimeManifest takes no lock).
import * as fs from "node:fs";
import * as path from "node:path";

const [ompSrc, keyOut, manifestDir] = process.argv.slice(2);
if (!ompSrc || !keyOut || !manifestDir) {
	console.error("usage: omp-plan.ts <omp-src> <key-out> <manifest-dir>");
	process.exit(2);
}

const unused = (name: string) => () => {
	throw new Error(`${name} is stubbed in this check`);
};

Bun.plugin({
	name: "omp-workspace-stubs",
	setup(build) {
		build.module("@oh-my-pi/pi-utils", () => ({
			loader: "object",
			exports: {
				ensureRuntimeInstalled: unused("ensureRuntimeInstalled"),
				getFastembedRuntimeDir: unused("getFastembedRuntimeDir"),
				installRuntimeModuleResolver: unused("installRuntimeModuleResolver"),
				resolveRuntimeModule: unused("resolveRuntimeModule"),
				$env: {},
				logger: { debug() {}, info() {}, warn() {}, error() {} },
			},
		}));
		build.module("@oh-my-pi/pi-natives", () => ({
			loader: "object",
			exports: { FileLock: class {} },
		}));
	},
});

// Dynamic: the source tree arrives as an argument, and the stubs must be
// registered before these modules resolve their imports.
const { fastembedRuntimeInstallPlan } = await import(
	path.join(ompSrc, "packages/mnemopi/src/core/fastembed-runtime.ts")
);
const { writeRuntimeManifest } = await import(path.join(ompSrc, "packages/utils/src/runtime-install.ts"));

const plan = fastembedRuntimeInstallPlan();
fs.writeFileSync(keyOut, plan.versionKey);
await writeRuntimeManifest(manifestDir, plan.install);
