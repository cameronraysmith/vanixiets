# Commit message wording

A commit message is read months later by somebody who maintains this kind of software, does not know the project's internal discussions, and may have found the commit through a search or `git blame`.
Name what changed in the terms that this reader would use and search for, and write the rest as you would explain it to a colleague.
Ordinary words are fine. A term is wrong when the reader has to guess what it stands for, whether it is homemade or needlessly technical.

| Instead of | Write | Because |
|---|---|---|
| `feat: tell of each request in one span, and say errors by number` | `feat: record one trace span per request and log error codes` | "tell of" and "by number" hide the two terms that the reader searches for |
| `perf(nix-daemon): elevate cgroup v2 cpu.weight delegation for store worker processes relative to sandboxed builders` | `perf(nix-daemon): give the daemon a higher CPU weight than builds` | the same fact, understood at first reading |

- The subject has the form of Conventional Commits, at most 72 characters, and says what the commit changes.
- The body says what was wrong or missing before and what is different now. Leave out what the diff shows as well, and keep it short for a small change.
- State a reason, a measurement or a test result only where it is known.
- Wrap lines at 72 characters. No emojis, issue numbers or mentions of people.
