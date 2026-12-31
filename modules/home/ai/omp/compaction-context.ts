import type { ExtensionAPI } from "@oh-my-pi/pi-coding-agent";

// Without this, a summary repeats the style preferences of the summary before
// it, and a wrong one outlives its correction. A rule without its source or
// end stays in force after its reason is gone. omp adds the context to the
// prompt of the methods `remote` (Anthropic models) and `soft`. The method
// `handoff` ignores it, and the other methods write no summary.
export default function compactionContext(pi: ExtensionAPI): void {
	pi.on("session.compacting", () => ({
		context: [
			"Do not write style or wording preferences into this summary; AGENTS.md and the skills are loaded separately. Keep corrections from the user as dated quotations with what they were about.",
			'Give each rule its source, its reason and the date it ends, as far as the session shows them. Keep a rule for which it shows no source, and write "(source unknown)" after it.',
		],
	}));
}
