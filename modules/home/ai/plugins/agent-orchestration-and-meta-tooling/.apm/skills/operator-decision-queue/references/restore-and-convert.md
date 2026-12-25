# Restoring and converting a queue

Read this when a queue is damaged and the human asks for an earlier state, or when `logs/todo/<session>.md` is a symlink.
These are the only two cases in which the queue file is replaced, and a session does it only to its own queue.

## Restoring from history

Restore only on the human's word.
First copy the damaged queue into its history: it may hold marks that no history file has.
Then copy the history file they chose over the queue and take a history copy again.
Compare the two copies, tell the human which marks and replies the restored queue lacks, and tell them to reopen it.

```bash
session=north                                   # this session's name, lower case
chosen=20261201-140500                          # the history file the human chose
saved=$(date +%Y%m%d-%H%M%S)
cp "logs/todo/$session.md" "logs/todo/$session/$saved.md" &&
  sleep 1 &&                                    # so that the second copy gets a name of its own
  cp "logs/todo/$session/$chosen.md" "logs/todo/$session.md" &&
  cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md" &&
  diff "logs/todo/$session/$saved.md" "logs/todo/$session.md"   # status 1: they differ, as expected
```

## Converting a queue kept behind a link

A queue can be found kept as dated snapshots, with `logs/todo/<session>.md` a symlink to the newest.
An editor that resolved the link when it opened the file goes on showing that snapshot, so the human marks a file the session has left behind.
Convert it once, before your next change; run again, the commands do nothing:

```bash
session=north                                   # this session's name, lower case
queue="logs/todo/$session.md"
if [ -L "$queue" ]; then
  cp -L "$queue" "$queue.new" &&
    mv -f "$queue.new" "$queue" &&
    cp "$queue" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
fi
```

When the link's target is missing, the link stays as it is: tell the human, and do not create a queue.
The old snapshots stay in `logs/todo/<session>/` as the start of the history.

Tell the human once that `logs/todo/<session>.md` is now the file itself, and that a view opened before the conversion still shows the old snapshot and has to be opened again.

A mark saved into a snapshot after a newer one existed was never read.
This loop prints every history file that changed after a later copy was taken:

```bash
session=north                                   # this session's name, lower case
prev=
for copy in "logs/todo/$session"/*.md; do
  [ -e "$copy" ] || continue
  if [ -n "$prev" ] && [[ $(date -r "$prev" +%Y%m%d-%H%M%S) > $(basename "$copy" .md) ]]; then
    echo "changed after a later copy was taken: $prev"
  fi
  prev=$copy
done
```

Compare each with the queue, and act on any mark or human line found only there.
A file changed within seconds of the later copy, or equal to the queue, holds nothing to act on.
Run the loop again after the human says they have reopened the queue, to catch a mark saved in the meantime.
