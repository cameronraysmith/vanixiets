// Loads onnxruntime-node and fastembed from the runtime directory given as
// argv[2]. Requiring onnxruntime-node dlopens onnxruntime_binding.node and
// libonnxruntime.so, and importing fastembed loads the tokenizers binding,
// so this fails when a native addon cannot find its libraries.
import * as path from "node:path";

const runtime = process.argv[2];
if (!runtime) {
	console.error("usage: load.ts <runtime-dir>");
	process.exit(2);
}
const nodeModules = path.join(runtime, "node_modules");

const ort = require(path.join(nodeModules, "onnxruntime-node"));
if (typeof ort.InferenceSession?.create !== "function") {
	throw new Error("onnxruntime-node loaded without InferenceSession.create");
}
// Dynamic: the runtime directory arrives as an argument.
const fastembed = await import(path.join(nodeModules, "fastembed"));
if (typeof fastembed.FlagEmbedding?.init !== "function") {
	throw new Error("fastembed loaded without FlagEmbedding.init");
}
console.log("onnxruntime-node and fastembed loaded");
