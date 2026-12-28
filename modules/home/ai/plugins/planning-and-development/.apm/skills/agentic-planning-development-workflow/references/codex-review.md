# Codex review at the code-review gate

The codex CLI, a model of another family than the author, reviews the change and gives evidence for the `roborev` gate.
It is advisory in all three modes: a person decides whether the unit advances, and a pass alone advances nothing; AFK too waits for the person's verdict.
It does not replace superpowers:requesting-code-review, and it has no part in the `documenter` gate.

The diff goes to OpenAI, so codex needs network access and a login, and fails in a sandbox without network.

## The range

Review exactly the commits of the change, as `git diff BASE TIP` with two commit ids.
That depends neither on the working copy nor on `HEAD`, so sibling chains in the same checkout stay out.
Resolve both ids anew for every review, since a development join is reshaped during a session and an old id silently reviews the wrong range.

In a development join (`BOOKMARK` is the change's bookmark, and `main` the base branch):

```bash
jj log --ignore-working-copy --no-graph -r 'BOOKMARK & parents(@-)' -T 'commit_id ++ "\n"'   # must print one id
TIP=$(jj log --ignore-working-copy --no-graph -r 'BOOKMARK' -T 'commit_id')
BASE=$(jj log --ignore-working-copy --no-graph -r 'parents(roots(::BOOKMARK ~ ::(parents(@-) ~ BOOKMARK) ~ ::main))' -T 'commit_id')
git cat-file -t "$TIP"    # must print: commit
git cat-file -t "$BASE"   # must print: commit
```

- If the first command prints nothing, the bookmark is not a parent of the join, and the way BASE is computed does not hold. Derive it differently and have the orchestrator confirm it before you go on.
- If either check prints anything but `commit`, stop. An empty BASE, as when the chain is already in main, would otherwise make git compare with the dirty working copy, and several ids run together name nothing. Check the ids one at a time, since `git cat-file -t` takes one object.
- Do not take the merge-base with main here: it can let commits of sibling chains into the diff.
- `--ignore-working-copy` keeps the review from snapshotting the working copy.

In a plain git repository without a join, use `BASE=$(git merge-base main BRANCH)` and `TIP=$(git rev-parse BRANCH)`, with the same two checks.

## The call

Use `codex exec` and not `codex review` or `codex exec review`: these do not support `--output-schema`, so the verdict could not be read by a program.

```bash
printf '%s' "$WRAPPER_PROMPT" \
  | codex exec -C "$REPO" -s read-only --ignore-user-config \
      -m "$MODEL" --effort "$LEVEL" \
      --output-schema "$SCHEMA_JSON_PATH" \
      -o "$OUT_JSON_PATH"
```

- This was run with codex-cli 0.180.0. Look at `codex exec --help` when the version differs; before `--effort` existed, the level was set with `-c model_reasoning_effort="$LEVEL"`.
- Take `MODEL` from `codex debug models`, which lists the models and the effort levels of each. Names go out of use, and without `-m` the default can be a model the account may not use, which ends the run with an error.
- `-s read-only` is enough, because codex runs only `git diff` and `git log`. It does not bind MCP servers, so `--ignore-user-config` leaves the person's configured servers out of the review.
- In a new setup, check once that the result matches the schema and that every `code_location` names a file of the reviewed chain.

Choose the level by the change; a person may override it:

| Level | For |
|---|---|
| low | trivial, mechanical or docs-only changes |
| medium | an ordinary feature or fix, the default |
| high | large or complex diffs, and changes to areas where an error is costly: secrets, deployment, schemas, security, irreversible operations |
| xhigh | changes about to be archived, and work classified Complex or Chaotic in the Cynefin sense |

## The prompt

Put the two resolved ids in place of `BASE` and `TIP`:

```text
You are reviewing a single change set as a code reviewer from a different model family than the author.

Obtain the change set by running exactly these two commands and review ONLY their output:

    git diff BASE TIP
    git log --no-patch BASE..TIP

The first is the change's diff; the second is the in-range commit messages that state what the
change claims to accomplish.

Do not inspect uncommitted or working-copy changes, the HEAD commit, the index, or any commit
outside the BASE..TIP range. Sibling chains of unrelated work are present in this working copy
and are out of scope; reviewing anything outside the output of those two commands is an error.

Review for two things:
  1. Correctness bugs in the diff.
  2. Spec and scope discipline: does the change accomplish what its commit messages claim,
     no more and no less?

Set `overall_correctness` to EXACTLY one of the enum values "correct" or "incorrect", with no other phrasing.

Your final message MUST be a single JSON object matching the provided output schema, and nothing else.
```

## The output schema

Write it to a temporary file; do not add a tracked one.
OpenAI's strict form wants every property in `required` and `additionalProperties: false` on every object.
Priority 0 is the most severe; `code_location` is `path:line` or empty.

```json
{
  "type": "object",
  "additionalProperties": false,
  "required": ["overall_correctness", "overall_explanation", "overall_confidence_score", "findings"],
  "properties": {
    "overall_correctness": { "type": "string", "enum": ["correct", "incorrect"] },
    "overall_explanation": { "type": "string" },
    "overall_confidence_score": { "type": "number", "minimum": 0, "maximum": 1 },
    "findings": {
      "type": "array",
      "items": {
        "type": "object",
        "additionalProperties": false,
        "required": ["title", "body", "priority", "confidence_score", "code_location"],
        "properties": {
          "title": { "type": "string" },
          "body": { "type": "string" },
          "priority": { "type": "integer", "minimum": 0, "maximum": 3 },
          "confidence_score": { "type": "number", "minimum": 0, "maximum": 1 },
          "code_location": { "type": "string" }
        }
      }
    }
  }
}
```

## From verdict to decision

Compare `overall_correctness` by equality, never by substring: "incorrect" contains "correct".
A run that failed or left no valid result is no verdict.

Show the person all findings, through the orchestrating session where there is one, grouped by priority.
Flag as the recommended set to address those with priority 0 or 1, together with an overall `incorrect`.
They choose, and their choice moves the unit, not the threshold:

- **Accept**: address the chosen findings, verify the fixed state again as before the review, accept the rest, and go on to `documenter`. If that verification fails, the unit goes back.
- **Send back**: the chosen findings become fix tasks, and the unit goes back as [board-and-gates.md](board-and-gates.md) §"The way back" says, with the FAIL box and the counter in HIL.

Keep the full result in the change directory, for example as `out.json`, and post a short summary as a Linear comment by the rules of `openspec-linear-sync`; if posting fails, log it and go on.

## Panel mode for contested or critical verdicts

One run is a sample: repeated on the same commit, the same review gives both verdicts, and most findings do not recur.
So a single pass may be luck and a single fail may be noise.
Panel mode repeats the identical run, with the same prompt, schema, model, level, BASE and TIP, K times in all; K is 3 unless the person names another number.
It costs K times as much, so it is never the default.

- The verdict is the majority. A tie counts as `incorrect`.
- A finding stays in the recommended set only if it recurs in at least `floor(K/2)+1` runs, matched by `code_location` and topic. The others are shown as advisory.

When to use it:

- **After the first run**, which then counts as run 1 of K: before a unit is sent back on findings, to see whether they recur, and before a critical change advances on one clean pass.
- **From the start**, with K at least 3: for changes about to be archived, security-relevant or irreversible ones, and work classified Complex or Chaotic. The person can ask for it, for example "panel mode with K=3".
- **Not at all** for a trivial or docs-only change, or a low-stakes one with a clean first run.
