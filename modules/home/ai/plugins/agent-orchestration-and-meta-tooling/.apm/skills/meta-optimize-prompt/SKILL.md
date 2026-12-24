---
name: meta-optimize-prompt
description: Rewrite a prompt draft for a Claude model and report what changed. Use when a system prompt, an API prompt or an assistant's instructions should be improved, or carried over from an earlier model. For a brief to a capable agent, use collaborative-inquiry instead.
argument-hint: <prompt-draft>
disable-model-invocation: false
---
# Optimize a prompt

Rewrite the draft at the end of this file, keep its intent, and change only what helps its use.

## First

1. Settle what a good answer looks like, whether this is a single request, a system prompt or an agent's instructions, and which model runs it.
   Take a default for what the draft leaves open, and say which.
2. If the draft is a brief for a capable agent, write it as the `collaborative-inquiry` skill's "Briefing another agent" section describes; a block of rules and a prescribed process work against such a reader.
3. Read the page for the target model, linked from [Anthropic's prompting best practices](https://platform.claude.com/docs/en/build-with-claude/prompt-engineering/claude-prompting-best-practices).
   Models differ in ways that contradict each other, and advice measured on one is only a guess for the next.

## What goes wrong in drafts

- **Requests for written reasoning.** A `<thinking>` section, a scratchpad or a `reasoning` field in the output, also inside examples, can make current models refuse with the category `reasoning_extraction`.
  Ask for a short explanation or the evidence, or let the caller read summarized thinking blocks.
- **Prefilled answers.** From the 4.6 models on, a request that ends with a partly written assistant turn returns an error.
  Use structured outputs, or a tool with an enum field for a classification.
- **Thinking budgets.** From the 4.7 models on, `budget_tokens` returns an error; 4.6 still accepts it, deprecated.
  Use adaptive thinking and set the effort, and leave room in `max_tokens`, which covers thinking and answer together.
- **Hand-written reasoning steps.** A general instruction to reason carefully usually does better than a prescribed sequence.
- **Shouting.** "CRITICAL: You MUST use this tool" was written for models that used tools too rarely and makes later ones use them too often.
  Write "Use this tool when …".
- **"Verify your answer against …"** helps most models, but Claude Opus 5 checks its work unasked and then checks too much.
- **"Can you suggest some changes?"** may bring suggestions only. Say "change this function" when the change is wanted.
- **Prohibitions without a reason.** Say what to do instead, and why, because the model applies a reason to cases the rule does not name.
- **Long documents after the question.** Put them first and the question last.

Never remove from a draft a limit on actions that are hard to undo or that reach shared systems or other people's data, and never soften one while calming its wording.
An agent's prompt that lets it act and has no such limit gets one: ask before such an action.

## Answer

Return four parts:

- `<analysis>`: where the prompt will run, and which weaknesses matter there.
- `<optimized_prompt>`: the complete prompt, ready to use.
- `<improvements_made>`: each change with its reason.
- `<usage_notes>`: variables to fill in, the model and effort assumed, and what was not tried. A rewritten prompt is a guess until it has run on real cases beside the old one.

## Draft

$ARGUMENTS
