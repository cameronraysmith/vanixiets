# An event model in Lean

A small hotel: the manager adds rooms, guests book them, and automation records departures and checks guests out.
The code blocks on this page are one file in this order, and it type-checks with core Lean alone.

## Who acts, and what can happen

```lean
set_option autoImplicit false

namespace Hotel

inductive Actor where
  | manager
  | guest
  | automation
  deriving DecidableEq

inductive Command where
  | addRoom (room : Nat)
  | bookRoom (room : Nat)
  | recordDeparture (room : Nat)
  | checkOut (room : Nat)

def Command.actor : Command → Actor
  | .addRoom _ => .manager
  | .bookRoom _ => .guest
  | .recordDeparture _ | .checkOut _ => .automation

inductive Event where
  | roomAdded (room : Nat)
  | roomBooked (room : Nat)
  | guestLeft (room : Nat)
  | guestCheckedOut (room : Nat)

inductive Refusal where
  | wrongActor
  | roomExists
  | roomNotFree
  | guestNotThere
  | guestStillThere
```

`Command.actor` is the swimlane of each command.
The fields of a command are what its form asks for, and the fields of an event are what is worth recording.

## The rules

```lean
inductive Room where
  | absent
  | free
  | booked
  | vacated

def Room.evolve (room : Nat) (state : Room) : Event → Room
  | .roomAdded r | .guestCheckedOut r => if r = room then .free else state
  | .roomBooked r => if r = room then .booked else state
  | .guestLeft r => if r = room then .vacated else state

def roomAfter (history : List Event) (room : Nat) : Room :=
  history.foldl (Room.evolve room) .absent

def decide (history : List Event) : Command → Except Refusal (List Event)
  | .addRoom r => match roomAfter history r with
    | .absent => .ok [.roomAdded r]
    | _ => .error .roomExists
  | .bookRoom r => match roomAfter history r with
    | .free => .ok [.roomBooked r]
    | _ => .error .roomNotFree
  | .recordDeparture r => match roomAfter history r with
    | .booked => .ok [.guestLeft r]
    | _ => .error .guestNotThere
  | .checkOut r => match roomAfter history r with
    | .vacated => .ok [.guestCheckedOut r]
    | .booked => .error .guestStillThere
    | _ => .error .guestNotThere
```

`decide` answers with new events or with a refusal, and a refused command leaves nothing behind.
Saving the events is an effect and stands in the specification only as a signature, one that asks for the version the decision was made on; `spec-anchored-architecture` shows it in `references/worked-map.md`.

## What an actor sees

```lean
def freeRooms (history : List Event) : List Nat :=
  history.foldl (init := []) fun rooms event => match event with
    | .roomAdded r | .guestCheckedOut r => rooms ++ [r]
    | .roomBooked r => rooms.erase r
    | .guestLeft _ => rooms
```

A read model is a function of the events alone, so a field that no event supplies cannot be shown.

## A workflow in time

```lean
structure Step where
  actor : Actor
  command : Command

def step (history : List Event) (s : Step) : Except Refusal (List Event) :=
  if s.actor = s.command.actor then
    (decide history s.command).map (history ++ ·)
  else
    .error .wrongActor

def run (flow : List Step) : Except Refusal (List Event) :=
  flow.foldlM step []

def oneStay : List Step := [
  ⟨.manager, .addRoom 7⟩,
  ⟨.guest, .bookRoom 7⟩,
  ⟨.automation, .recordDeparture 7⟩,
  ⟨.automation, .checkOut 7⟩]
```

`run` plays a workflow from the start and yields its events, or the refusal that stopped it.
A picture in time is drawn from the steps and these events, with one lane for each actor.

## Scenarios

```lean
example : run oneStay = .ok
    [.roomAdded 7, .roomBooked 7, .guestLeft 7, .guestCheckedOut 7] := rfl

example : (run oneStay).map freeRooms = .ok [7] := rfl

-- Given a booked room, when another guest books it, then the booking is refused.
example : decide [.roomAdded 7, .roomBooked 7] (.bookRoom 7) = .error .roomNotFree := rfl

-- Given a guest who is still there, when the check-out runs, then it is refused.
example : decide [.roomAdded 7, .roomBooked 7] (.checkOut 7) = .error .guestStillThere := rfl

example : step [.roomAdded 7] ⟨.manager, .bookRoom 7⟩ = .error .wrongActor := rfl

end Hotel
```

Each `example` is checked whenever the file is compiled.
Let the check-out of a guest who is still there succeed, and Lean reports a mismatch; rename `guestLeft` in `Event` alone, and every function and workflow that uses it stops compiling.
