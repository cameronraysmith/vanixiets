# linear-cli: the commands of the overlay

`linear <command> --help` and `linear skill show <command>` decide every flag; the commands here were checked against the help of linear-cli 4.3.0.
`<slug>` is `workspace.slug` from `openspec/linear.yaml`, `<id>` the issue, for example ENG-123.
Run nothing here before the workspace gate of `SKILL.md` has passed.

## Verbs

Every command carries `--workspace <slug>`, reads included.
Pass Markdown in a file, not inline, and add `--no-input` in scripts so that no prompt can hang them.

| Operation | Command |
|---|---|
| Confirm the workspace | `linear auth whoami` |
| Candidates for the registry, for the person to choose from | `linear team list`, `linear project list`, `linear label list` |
| Backlog candidates, for the person to choose from | `linear issue query --team <KEY> --state Backlog --json` |
| Read the issue and its comments | `linear issue view`, `linear issue comment list` |
| Write a state | `linear issue update --state "<name>"` |
| Write the description | only by the recipe below |
| Post a comment | `linear issue comment add --body-file <file>` |
| Project documents | `linear document list`, `create`, `update` |

- `issue query`, `document list` and the other lists stop at a default limit, 50 for these two; pass `--limit all` where a missing entry would mislead.
- `linear issue mine` shows only the caller's own issues, so it does not serve for candidates.
- `document create`, `document update`, `issue update` and `issue comment add` have no `--json`, so read an id back with a list or view.
- Use `linear api` (GraphQL) only where no command reads back the id of something just created. Moving a document to another project is `linear document update <id> --project <p>`.

## A transition

```bash
linear auth whoami --workspace <slug>     # must report the workspace the person means
CUR=$(linear issue view <id> --json --no-comments --no-download --workspace <slug> | jq -er '.state.name') \
  || echo "state unreadable: write nothing" >&2
```

Compare `$CUR` with the phase in the files and with `last_synced_state`, as [lifecycle.md](lifecycle.md) §"When a state may be written" says.
Only if both conditions hold:

```bash
linear issue update <id> --state "In Progress" --workspace <slug>
comment=$(mktemp)
printf 'Implementation has begun from the bound OpenSpec change.\n' > "$comment"
linear issue comment add <id> --body-file "$comment" --workspace <slug>
```

Write the ledger afterwards: the new `last_synced_state` only if the update succeeded, and in `attempt_log` what failed or was posted.

At code review a second comment may sum up the codex findings of this very run: the verdict and the findings flagged for triage, in panel mode the majority verdict and the findings that recurred.

## Description sync recipe

`<change-dir>/linear-description.md` holds the description as Linear returned it after the last sync.
Compare with that text and not with the one that was sent, because Linear may store Markdown in another form than it received.

```bash
last="<change-dir>/linear-description.md"
tmp=$(mktemp -d)
<distill proposal.md business sections into "$tmp/body.md">
read_description() {
  linear issue view <id> --json --no-comments --no-download --workspace <slug> > "$tmp/issue.json" \
    && jq -er 'if has("description") then .description // "" else error("no description field") end' "$tmp/issue.json" > "$1"
}
if ! read_description "$tmp/now.md"; then
  echo "not written: the present description could not be read" >&2
elif cmp -s "$tmp/now.md" "$tmp/body.md"; then
  echo "nothing to write: Linear already holds this text"
  cp "$tmp/now.md" "$last"
elif { [ -f "$last" ] && cmp -s "$tmp/now.md" "$last"; } \
  || { [ ! -f "$last" ] && ! grep -q '[^[:space:]]' "$tmp/now.md"; }; then
  if linear issue update <id> --description-file "$tmp/body.md" --workspace <slug> && read_description "$tmp/after.md"; then
    diff -u "$tmp/body.md" "$tmp/after.md"
    echo "read back: $tmp/after.md"
  fi
else
  echo "not written: a person has changed the description" >&2
  if [ -f "$last" ]; then diff -u "$last" "$tmp/now.md"; else cat "$tmp/now.md"; fi
fi
```

This recipe has run only against a stand-in for `linear`, so watch its first real run and compare the issue afterwards.
Where Linear stores the text in another form than it was sent, the second branch never applies and the same text is written again, which changes nothing.

Look at the difference between the text sent and the text read back.
If it is formatting only, copy the text read back to `linear-description.md`; if words differ, somebody edited in between: leave the file as it is and show the person the difference.
When the person has decided that their text may be replaced, or it has been taken into proposal.md, copy the text they saw (`$tmp/now.md`) to `linear-description.md` and run the recipe again, so that a still newer edit stops it once more.

A small window remains between reading and writing: an edit made in that moment is overwritten.
linear-cli 4.3.0 offers no conditional update (`linear issue update --help`), and Linear's `issueUpdate` mutation takes no expected version either, so keep the two calls next to each other as above.

## Archive mirror

One document per capability of the change, titled `OpenSpec: <capability>` and holding the main spec after the archive.
Its body is replaced in full each time.

Shell variables do not survive from one tool call to the next, so the three blocks below pass their values through files in one directory, `<state>`, whose path the first block prints.
Save each block as a file and run it with `bash <file>`: `exit` then ends only the block.

First, while the change is still active, note the planning root and the capabilities; `openspec status --change` fails once the change is archived.

```bash
state=$(mktemp -d)
openspec status --change "<change>" --json > "$state/status.json" \
  && jq -er 'if .planningHome.kind == "repo" then .planningHome.root else "" end' "$state/status.json" > "$state/planning_root" \
  && jq -r '.artifactPaths.specs.existingOutputPaths[] | split("/")[-2]' "$state/status.json" > "$state/caps.part" \
  && mv "$state/caps.part" "$state/caps" \
  || { echo "capabilities not read: do not archive yet" >&2; exit 1; }
echo "<state> is $state; capabilities:"; cat "$state/caps"
```

If the block fails, or lists no capability although the change has delta specs, the reading failed: repeat it before you archive.
This shape was checked with openspec 2.4.2 and is not promised to stay, so look at it again after an update.
If the file `planning_root` holds only an empty line, the planning home is not a repository with one directory of main specs: the mirror then skips every capability; do not guess a path.

Then do the readiness checks, sync the delta specs and archive with `openspec-archive-change`.
Go on only when the archive has succeeded.
If `<state>` is lost by then, make a new directory: `caps` lists the directories under `specs/` of the archived change, one per line, and `planning_root` holds the root of the repository.

Run the mirror from the root of the repository.
`<pslug>` is the change's `linear_project`, empty if it has none, and `<p>` is `projects."<pslug>".id`.
The `yq` calls are written for the Python `yq`, a wrapper of jq, whose `yq --version` prints only a name and number; the Go program of the same name takes other arguments.

```bash
state="<state>"
rm -f "$state/unmirrored"   # left by an earlier run
caps=$(cat "$state/caps") && planning_root=$(cat "$state/planning_root") \
  || { echo "nothing mirrored: the capabilities are not known" >&2; exit 1; }
tmp=$(mktemp -d)
unmirrored=""
skip() { unmirrored="$unmirrored $1"; echo "not mirrored: $1: $2" >&2; }   # also goes into the attempt log
find_document() {   # sets DOC_ID, empty if there is none; fails if that cannot be told
  linear document list --project <p> --limit all --json --workspace <slug> > "$tmp/docs.json" \
    && DOC_ID=$(jq -er --arg t "OpenSpec: $1" \
      '[.[] | select(.title == $t) | .id] | if length > 1 then error("several documents have this title") else (.[0] // "none") end' \
      "$tmp/docs.json") || return 1
  if [ "$DOC_ID" = none ]; then DOC_ID=""; fi
}
for cap in $caps; do
  spec="$planning_root/openspec/specs/$cap/spec.md"
  if [ -z "<pslug>" ]; then skip "$cap" "no linear_project bound"; continue; fi
  if [ -z "$planning_root" ]; then skip "$cap" "no single directory of main specs"; continue; fi
  if [ ! -f "$spec" ]; then skip "$cap" "no main spec"; continue; fi
  if yq -e --arg c "$cap" '(.defaults.archive_documents.unmirrored // []) | any(. == $c)' openspec/linear.yaml >/dev/null; then
    skip "$cap" "exceeds Linear's document size limit"; continue
  fi
  DOC_ID=$(yq -r --arg c "$cap" '.projects."<pslug>".archive_documents[$c].id // ""' openspec/linear.yaml) \
    || { skip "$cap" "registry unreadable"; continue; }
  if [ -z "$DOC_ID" ]; then
    find_document "$cap" || { skip "$cap" "documents could not be searched"; continue; }
    if [ -z "$DOC_ID" ]; then
      linear document create --project <p> --title "OpenSpec: $cap" --content-file "$spec" --workspace <slug> \
        || { skip "$cap" "create failed"; continue; }
      if find_document "$cap" && [ -n "$DOC_ID" ]; then
        echo "enter in the registry: $cap $DOC_ID"
      else
        echo "created, but its id could not be read back; look it up and enter it in the registry: $cap" >&2
      fi
      continue
    fi
    echo "enter in the registry: $cap $DOC_ID"
  fi
  linear document update "$DOC_ID" --title "OpenSpec: $cap" --content-file "$spec" --workspace <slug> \
    || skip "$cap" "update failed"
done
printf '%s' "$unmirrored" > "$state/unmirrored"   # exists only if the loop ran to its end
```

- Create a document only after a search that succeeded and found none. A failed search that counts as "none" creates a second document; so does a search that stops at 50 entries, or a filter for `.nodes[]`, since `document list --json` returns a plain array.
- Enter the ids by hand under `projects."<pslug>".archive_documents."<capability>".id`. The Python `yq -y -i` would drop every comment in the file.
- Do not add `--force` to `document update` on your own: it replaces the text even where people's inline comments may lose their place. Without it such an update fails and is reported as not mirrored.

Last, write Done under the conditions of a transition, with a comment that is true.
The block writes neither Done nor a comment when the capabilities are unknown or the mirror did not run to its end: run the mirror again, check the conditions of a transition anew, and then run this block.
It posts no comment when Done could not be written.

```bash
state="<state>"
caps=$(cat "$state/caps") && unmirrored=$(cat "$state/unmirrored") \
  || { echo "neither Done nor a comment written: the mirror has not run to its end" >&2; exit 1; }
linear issue update <id> --state "Done" --workspace <slug> \
  || { echo "Done not written, no comment posted" >&2; exit 1; }
comment=$(mktemp)
if [ -z "$caps" ]; then
  printf 'The OpenSpec change is archived. It names no capability, so no spec was mirrored.\n' > "$comment"
elif [ -z "$unmirrored" ]; then
  printf 'The OpenSpec change is archived and its canonical specs are mirrored to the project documents.\n' > "$comment"
else
  printf 'The OpenSpec change is archived. These specs were not mirrored to project documents and are current only in the repository:%s.\n' "$unmirrored" > "$comment"
fi
linear issue comment add <id> --body-file "$comment" --workspace <slug>
```
