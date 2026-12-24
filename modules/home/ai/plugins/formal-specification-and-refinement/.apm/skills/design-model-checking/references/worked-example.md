# Worked example: write "pending", act, write "done"

A program handles one request, such as a payment.
It writes "pending" to its store, sends the request to a receiver, and writes "done".
It may crash between any two steps, it is started again after a crash, and it may be started twice at once.

Four requirements:

- **R1:** the request is never carried out twice.
- **R2:** a request recorded as done has been carried out.
- **R3:** at some time the request is recorded as done.
- **R4:** a request recorded as done is never recorded as pending again.

The first design says: at the start, read the record; unless it says "done", write "pending", send, and write "done".
A record that says "pending" is therefore tried again.

## The model

One file holds the first design, the three remedies and a planted fault; `Design` picks one of them.
Save it as `Pending.tla`.

```tla
------------------------------ MODULE Pending ------------------------------
\* One request: record it as pending, send it to a receiver, record it as done.
\* Describes: the design "handling one request"; no code yet.
\* Bounds: one request, the processes in Procs, at most MaxCrash crashes.
\* Leaves out: a store that fails or answers unclearly, a request that is lost
\* on the way or arrives late, and a receiver that forgets a key it has seen.
\* Assumes: each step below is indivisible, and a crashed process starts again.
EXTENDS Naturals
CONSTANTS Procs, Design, MaxCrash
ASSUME Design \in {"retry", "claim", "key", "guarded", "doneFirst"}

VARIABLES
  rec,      \* the stored record; survives a crash
  effects,  \* how often the receiver has carried the request out
  pc,       \* the next step of each process; lost in a crash
  crashes   \* crashes so far
vars == <<rec, effects, pc, crashes>>

Init == /\ rec = "none" /\ effects = 0 /\ crashes = 0
        /\ pc = [p \in Procs |-> "read"]

Goto(p, step) == pc' = [pc EXCEPT ![p] = step]

\* Every design but "claim" reads first and writes in a later step, so a slow
\* process may write on the strength of an old reading.
Read(p) ==
  /\ pc[p] = "read" /\ Design # "claim"
  /\ Goto(p, IF rec = "done" THEN "end" ELSE "write")
  /\ UNCHANGED <<rec, effects, crashes>>

\* "guarded": writing "pending" and seeing that the record is not "done" are
\* one step, so an old reading does no harm.
Write(p) ==
  /\ pc[p] = "write"
  /\ IF Design = "guarded" /\ rec = "done"
       THEN rec' = rec /\ Goto(p, "end")
       ELSE rec' = "pending" /\ Goto(p, IF Design = "doneFirst" THEN "finish" ELSE "send")
  /\ UNCHANGED <<effects, crashes>>

\* "claim": create the record in one step; whoever finds one stops.
Claim(p) ==
  /\ pc[p] = "read" /\ Design = "claim"
  /\ IF rec = "none" THEN rec' = "pending" /\ Goto(p, "send")
                     ELSE rec' = rec /\ Goto(p, "end")
  /\ UNCHANGED <<effects, crashes>>

\* "key" and "guarded": the request carries its own key, and the receiver
\* ignores a key it has already carried out.
Send(p) ==
  /\ pc[p] = "send"
  /\ effects' = IF Design \in {"key", "guarded"} /\ effects > 0 THEN effects ELSE effects + 1
  /\ Goto(p, IF Design = "doneFirst" THEN "end" ELSE "finish")
  /\ UNCHANGED <<rec, crashes>>

Finish(p) ==
  /\ pc[p] = "finish"
  /\ rec' = "done"
  /\ Goto(p, IF Design = "doneFirst" THEN "send" ELSE "end")
  /\ UNCHANGED <<effects, crashes>>

Crash(p) ==
  /\ crashes < MaxCrash /\ pc[p] \notin {"end", "down"}
  /\ crashes' = crashes + 1
  /\ Goto(p, "down")
  /\ UNCHANGED <<rec, effects>>

Restart(p) ==
  /\ pc[p] = "down"
  /\ Goto(p, "read")
  /\ UNCHANGED <<rec, effects, crashes>>

Step(p) == Read(p) \/ Write(p) \/ Claim(p) \/ Send(p) \/ Finish(p) \/ Restart(p)

\* Ending is allowed; any other state without a next step is a deadlock.
AllEnded == (\A p \in Procs : pc[p] = "end") /\ UNCHANGED vars

Next == (\E p \in Procs : Step(p) \/ Crash(p)) \/ AllEnded

\* A process that can take a step takes one eventually. A crash need not happen.
Spec == Init /\ [][Next]_vars /\ \A p \in Procs : WF_vars(Step(p))

\* Requirement R1: the request is never carried out twice.
AtMostOnce == effects <= 1
\* Requirement R2: a request recorded as done has been carried out.
DoneMeansSent == rec = "done" => effects >= 1
\* Requirement R3: at some time the request is recorded as done.
Finishes == <>(rec = "done")
\* Requirement R4: a request recorded as done is never recorded as pending again.
DoneIsFinal == [][rec = "done" => rec' = "done"]_vars
\* No promise: the first formula for R3 and R4, kept because it misses R4.
SettlesDone == <>[](rec = "done")
=============================================================================
```

The design that is to hold is checked for every promise; this is `guarded.cfg`:

```
SPECIFICATION Spec
CONSTANTS
  Procs = {p1, p2}
  Design = "guarded"
  MaxCrash = 2
INVARIANTS AtMostOnce DoneMeansSent
PROPERTIES Finishes DoneIsFinal
```

A configuration that is meant to fail lists only the promise it breaks, because a run stops at the first broken one.
So `retry.cfg` has `Design = "retry"` and, in place of the last two lines, `INVARIANT AtMostOnce`.
In the same way, `doneFirst.cfg` lists `INVARIANT DoneMeansSent`, `claim.cfg` lists `PROPERTY Finishes`, and `key.cfg` lists `PROPERTY DoneIsFinal`.
For the rows below with other numbers, change `Procs`, for instance to `{p1}`, or `MaxCrash`, and nothing else.

## The results

Run with tlx 0.3.3 (`-tlc`) and with Java TLC from TLA+ tools 1.7.4, which calls itself "TLC2 Version 2.19".
Both gave the same verdict in every row, and the same number of distinct states, which the table gives where the search went to its end.
`SKILL.md`, "Tools", has the two commands; for `guarded.cfg` both print:

```
Model checking completed. No error has been found.
382 states generated, 144 distinct states found, 0 states left on queue.
```

| Design | Processes, crashes | Verdict | Distinct states |
|---|---|---|---|
| `retry`, the first design | 2, 2 | `AtMostOnce` is broken | stopped at the fault |
| `retry` | 1, 2 | `AtMostOnce` is broken | stopped at the fault |
| `retry` | 2, 0 | `AtMostOnce` is broken | stopped at the fault |
| `claim`, the first remedy | 2, 2 | `Finishes` is broken | 87 |
| `key`, the second remedy, with `AtMostOnce`, `DoneMeansSent` and `SettlesDone` | 2, 2 | all three hold | 168 |
| `key` | 2, 2 | `DoneIsFinal` is broken | stopped at the fault |
| `key` | 2, 0 | `DoneIsFinal` is broken | stopped at the fault |
| `guarded`, the third remedy | 2, 2 | all promises hold | 144 |
| `guarded` | 3, 2 | all promises hold | 703 |
| `guarded` | 2, 3 | all promises hold | 205 |
| `doneFirst`, a planted fault | 2, 2 | `DoneMeansSent` is broken | stopped at the fault |

**The first design fails.**
With one process, tlx prints nine states; these are three of them:

```
Error: Invariant AtMostOnce is violated.
State 4: <Send(p1) line 50, col 3 to line 53, col 31 of module Pending>
/\ effects = 1
/\ crashes = 0
/\ rec = "pending"
/\ pc = (p1 :> "finish")

State 5: <Crash(p1) line 62, col 3 to line 65, col 31 of module Pending>
/\ effects = 1
/\ crashes = 1
/\ rec = "pending"
/\ pc = (p1 :> "down")

State 9: <Send(p1) line 50, col 3 to line 53, col 31 of module Pending>
/\ effects = 2
/\ crashes = 1
/\ rec = "pending"
/\ pc = (p1 :> "finish")
```

In the design's words: the program sends the request and crashes before it writes "done"; it starts again, finds "pending", and sends once more.
"Pending" cannot tell "not yet sent" from "sent, but not yet recorded".
The run without crashes fails too: the second process finds the "pending" of the first, which is still at work, takes it for a crashed attempt and sends as well.
The run with one process shows that a lock between processes would not be enough.

**The first remedy fails as well.**
In `claim`, a process creates the record in one step, and whoever finds a record stops.
Now `AtMostOnce` holds, but `Finishes` is broken: in TLC's trace, a process creates the record and crashes before it sends, and every later start finds "pending" and stops.
The request is never carried out.
Checked for the two invariants alone, this remedy passes in both checkers, so the fault shows only because one promise says that something happens in the end.
The trace of tlx crashes after the send instead: the two may show different orders for the same broken promise.

**The second remedy seemed to hold.**
In `key`, every attempt carries the same key, which belongs to the request and not to the attempt, and the receiver carries out each key once.
Trying again then carries nothing out twice, so the design may keep doing it.

At first R3 and R4 were one sentence, "the request ends recorded as done, and stays so", with the formula `<>[](rec = "done")`, which is `SettlesDone` in the model.
`key` passed it.
But the formula says only that from some moment on the record is always "done", and it allows the record to go from "done" back to "pending" before that moment.
The sentence was meant to forbid this.
Split into two promises, each with a formula that says the same as its sentence, the design fails `DoneIsFinal`; these are the last two of seven states from tlx:

```
Error: Action property DoneIsFinal is violated.
State 6: <Finish(p1) line 56, col 3 to line 59, col 35 of module Pending>
/\ effects = 1
/\ crashes = 0
/\ rec = "done"
/\ pc = (p1 :> "end" @@ p2 :> "write")

State 7: <Write(p2) line 34, col 3 to line 38, col 35 of module Pending>
/\ effects = 1
/\ crashes = 0
/\ rec = "pending"
/\ pc = (p1 :> "end" @@ p2 :> "send")
```

In the design's words: the second process read the record before the first one finished, was slow, and now writes "pending" over "done".
No crash is needed.

**The third remedy holds.**
`guarded` keeps the key and writes "pending" only if the record is not "done", checking and writing in one indivisible step, such as one conditional update in the database.
A slow process then finds "done" and stops.

## What the pass says

"R1 to R4 are checked in the design only, for one request, with three processes and two crashes and with two processes and three crashes, if a crashed process starts again and the receiver ignores a key it has already carried out."

Two bounds stay as they are, to keep the example short.
There is one request, because requests here share nothing; where they share a record or a limit, raise that bound too.
Sending and arriving are one step; a model that is to decide something about this design makes them two, so that a request can arrive after its sender has crashed.

Every promise has a variant that breaks it: `retry` for `AtMostOnce`, `doneFirst` for `DoneMeansSent`, `claim` for `Finishes`, `key` for `DoneIsFinal`.

If the receiver does not honour the key, a crash after the send leads to a second one, as in `retry`.
So the assumption goes into the design, with the time for which the receiver remembers a key: a slow process may send after that time.

In the code, three tests follow:

- Kill the program after the send and before "done", start it again, and count what the receiver carried out.
- Hold one process after its reading until the other has finished, then let it go on, and see that the record stays "done".
- Send the same key twice to the real receiver.
