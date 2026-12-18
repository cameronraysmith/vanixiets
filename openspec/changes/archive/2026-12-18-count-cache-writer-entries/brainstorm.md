# Brainstorm: count-cache-writer-entries

The scenario "A darwin host's caches are evaluated" under the requirement
"One cache writer per class" counts `lib/caches.nix`'s substituters as ten.
Four unused binary caches have since been removed from `lib/caches.nix`, so
the count is false while the requirement itself still holds: one definition,
`base-caches`, writes the list for each class, and nix-darwin still appends its
own `https://cache.nixos.org/` after it.

Options considered:
- Replace "ten" by the new count. The next change to the list would make it
  false again.
- State the scenario without a count. It then checks what the requirement is
  about, one writer and each entry once, and survives a change to the list.

Chosen: the scenario without a count. Nothing else in the capability depends
on the number of caches.
