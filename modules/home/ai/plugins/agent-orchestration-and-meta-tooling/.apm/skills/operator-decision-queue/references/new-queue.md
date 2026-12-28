# A new queue

Read this when you create a queue, after the test in the skill's section "The file" has said that the path does not exist.
Write the whole file with the write tool in this form, with your session's name and items.
The header, with its legend, its note on the shared counter and its warning about an editor conflict, is part of every queue.

```markdown
# NORTH todo queue

Session north, 2026-12-01 14:05.
Items carry their PR number once one exists, the date they entered the list, and their owner.
Every item keeps its code for life: D a decision for you, A an action for you, W work an agent owns; numbers come from `logs/todo/next-id`, shared by every session's queue.
Reply by code in any session, or mark here (`logs/todo/north.md`), save, and say "marked"; `logs/todo.md` is a read-only inbox of what every session is waiting on you for.
In a thread under an item, an entry starting with a session name and a colon (`NORTH:`) is that agent's; every other entry is yours.
Write each entry as a nested list item: indent it two spaces under the item and start it with `-` and a space.

Marks: [x] agree with the recommendation, [-] decline (write your alternative after the item), [?] discuss first, [ ] undecided.
If your editor shows a conflict after you mark, your mark is not saved: reload and mark again, or reply by code.

# Expedite

- [ ] D7 Deploy alpha: the hourly backup fix is on main, alpha still runs yesterday's generation and the job fails every hour. Recommended: deploy now. Since 12-01, owner north

# Decisions for you (the one that settles the most others first)

- [?] D12 The nightly import into `example/shop` stops when a supplier's file is larger than the server's memory, because its parser Y loads the file whole. Shall we replace Y by the parser X, which reads the file piece by piece? Yes: imports of any size run, and one day of work by an agent. No: files above 4 GB go on failing and are split by hand. You do nothing in either case. On 11-20 you were advised Y in session north, because it is smaller; the files have grown since. Recommended: yes. Since 12-01, owner BuildB
  - Does X build on darwin?
  - NORTH: Yes. We built X on your Mac today and imported last week's largest file, 6 GB, with it.
- [ ] D9 May we delete the 40 GB of old browser profiles in `~/old-profiles` on alpha, once an archive of 2 GB with their bookmarks and passwords has been checked? Yes: the originals are gone for good, and alpha has room for a month of backups. No: the backups stop in about a week, when the disk is full. Recommended: yes. Searched past sessions: nothing earlier. Since 11-30, owner north

# Actions for you

- [ ] A11 Plug your YubiKey into beta, run `enroll-key` there and touch the key when it blinks: about 2 minutes. Until then beta accepts only your password, because its new disk does not know the key yet. Since 12-01, owner you

# In flight

- [ ] W10 Darwin test account (change kqztmwpo): building. Since 12-01, owner BuildA
- [ ] W4 Nix bump #1234: publishing, approved, waiting in the merge queue. Since 11-30, owner north

# Blocked

- [ ] W3 ENG-12 parser upgrade: unblocks with upstream release 4.0. Since 11-28, owner north

# Scheduled

- [ ] W8 2026-12-04: dependency bump. Since 11-29, owner north

# Backlog

- [ ] W2 Dashboard for the build queue. Since 11-25, owner north

# Decided

- [x] D5 Yes: agents get a test account of their own on the Mac, apart from yours (12-01; W10)

# Done

- W1 Docs fix #1233
```

Then take the first history copy:

```bash
session=north                                   # this session's name, lower case
mkdir -p "logs/todo/$session"
cp "logs/todo/$session.md" "logs/todo/$session/$(date +%Y%m%d-%H%M%S).md"
```

The human marks in an editor open beside the session.
It must reload an unmodified view when the file changes, and offer a comparison instead of saving over a version it has not loaded, as Tern does; with any other editor the human reloads before marking.
In a rendered view they tick a checkbox or add a line.
In that view they do not type into a heading or an item's opening marker, where a keystroke can be saved as an escape such as `&#32;` that the inbox no longer matches.
