# A map of a small system

The system records runs that start and are closed later.
A command asks for a change, `decide` answers with events or a refusal, `evolve` applies an event to the state, and the store keeps the events.
The code blocks on this page are one file, `Map.lean`, in this order; it type-checks with core Lean alone.

## First version: how the parts fit

```lean
set_option autoImplicit false

namespace Map

inductive Run where
  | open (started : Nat)
  | closed (started ended : Nat) (ordered : started ≤ ended)

inductive Command where
  | close (at_ : Nat)

inductive Event where
  | closed (at_ : Nat)

inductive Refusal where
  | alreadyClosed
  | endsBeforeStart
  | conflict

structure Version where
  position : Nat

structure Store (m : Type → Type) where
  history : m (List Event × Version)
  append : (decidedOn : Version) → List Event → m (Except Refusal Version)

structure Architecture (m : Type → Type) where
  decide : Command → Run → Except Refusal (List Event)
  evolve : Run → Event → Run
  store : Store m
  handle : Command → m (Except Refusal Version)
```

What to notice:

- **A wrong state cannot be written.** A closed run carries a proof that it does not end before it starts.
- **Effects are only signatures.** `m` stands for whatever carries out reading and saving, so the map names no database.
- **Open behaviour stays open.** `Architecture` says that there is a `decide` and what it takes and returns, not yet what it answers.
- **The dangerous call asks for what makes it safe.** `append` demands the version the decision was made on, so whoever writes a save has to say which one it was.
- **`autoImplicit` is off.** Rename `Version` where it is declared and delete the first line: the file still type-checks, with `history`, `append` and `handle` now taking any type in its place. With the line, Lean reports the unknown name.

## Later: a settled rule and the allowed dependencies

Once the rule for closing a run is settled, write it as a function.
It can then be run, and its results are compared with those of the code from the first commit of that function on (`refinement-driven-development`).

```lean
def decide : Command → Run → Except Refusal (List Event)
  | .close at_, .open started =>
    if started ≤ at_ then .ok [.closed at_] else .error .endsBeforeStart
  | .close _, .closed .. => .error .alreadyClosed
```

The parts of the code and what each may use are data in the map, so that a program can compare them with the build files.

```lean
inductive Part where
  | domain
  | storage

def Part.name : Part → String
  | .domain => "shop-domain"
  | .storage => "shop-storage"

def Part.mayUse : Part → List Part
  | .domain => []
  | .storage => [.domain]

end Map
```

[names-and-dependencies.md](names-and-dependencies.md) builds that comparison for this map.
