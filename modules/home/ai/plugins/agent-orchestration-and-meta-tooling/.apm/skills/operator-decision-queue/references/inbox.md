# The inbox

Read this as the coordinating session, the one the human names, which alone generates `logs/todo.md`.
Regenerate it whole each time you update your own queue; nothing in it is written by hand.

```bash
{
  printf '# Inbox: everything waiting on you\n\n'
  printf 'Generated %s from every queue under `logs/todo/`; read-only.\n' "$(date '+%Y-%m-%d %H:%M %Z')"
  printf 'Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".\n'
  for queue in logs/todo/*.md; do
    [ -f "$queue" ] && [ -d "${queue%.md}" ] || continue
    session=$(basename "$queue" .md | tr '[:lower:]' '[:upper:]')
    awk -v s="$session" '
      /^# / { expedite = /^# Expedite/; keep = expedite || /^# (Decisions|Actions) for you/; item = 0; heading = $0; sub(/^# /, "", heading); sub(/ \(.*/, "", heading); next }
      /^- \[/ { item = !expedite || /^- \[.\] [DA][0-9]/ }
      keep && item && /^(- \[| +[^ ])/ { if (heading != shown) { print "\n## " s ": " heading; shown = heading }; print }
    ' "$queue"
  done
} > logs/todo.md
```

It gathers the items under Decisions for you and Actions for you of every queue, and the `D` and `A` items under Expedite, with their threads.
It reads a `logs/todo/<session>.md`, a regular file or a link, only when the directory `logs/todo/<session>/` stands beside it, so the roster, the counter and other files are skipped.
It finds sections by headings that begin `# Expedite`, `# Decisions for you` and `# Actions for you`, items by `- [`, and thread entries by their indentation: a queue that changes these forms vanishes from the inbox without an error.

The result has this shape:

```markdown
# Inbox: everything waiting on you

Generated 2026-12-01 14:05 EST from every queue under `logs/todo/`; read-only.
Reply by code in any session, or mark the item in its own queue (`logs/todo/<session>.md`), save, and say "marked".

## NORTH: Expedite
- [ ] D7 Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner north

## NORTH: Decisions for you
- [?] D12 The nightly import into `example/shop` stops when a supplier's file is larger than the server's memory, because its parser Y loads the file whole. Shall we replace Y by the parser X, which reads the file piece by piece? Yes: imports of any size run, and one day of work by an agent. No: files above 4 GB go on failing and are split by hand. You do nothing in either case. On 11-20 you were advised Y in session north, because it is smaller; the files have grown since. Recommended: yes. Since 12-01, owner BuildB
  - Does X build on darwin?
  - NORTH: Yes. We built X on your Mac today and imported last week's largest file, 6 GB, with it.

## NORTH: Actions for you
- [ ] A11 Plug your YubiKey into beta, run `enroll-key` there and touch the key when it blinks: about 2 minutes. Until then beta accepts only your password, because its new disk does not know the key yet. Since 12-01, owner you

## SOUTH: Decisions for you
- [ ] D13 May the dashboard at `status.example.net` use the colours of your other pages instead of Grafana's own? Yes: the colours change at the next deploy, and nothing else. No: it stays as it is. Recommended: yes, because red then means the same on every page. Since 12-01, owner south
```
