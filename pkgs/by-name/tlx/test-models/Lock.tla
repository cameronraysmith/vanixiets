---- MODULE Lock ----
\* Two processes share one lock. Guarded = FALSE removes the lock test, which
\* breaks MutualExclusion; WeakSpec weakens the fairness of Enter, which lets
\* one process starve and breaks NoStarvation.
CONSTANT Guarded

VARIABLE pc

Procs == {1, 2}

Init == pc = [p \in Procs |-> "idle"]

Request(p) == pc[p] = "idle" /\ pc' = [pc EXCEPT ![p] = "waiting"]

Enter(p) ==
    /\ pc[p] = "waiting"
    /\ Guarded => \A q \in Procs : pc[q] # "critical"
    /\ pc' = [pc EXCEPT ![p] = "critical"]

Leave(p) == pc[p] = "critical" /\ pc' = [pc EXCEPT ![p] = "idle"]

Next == \E p \in Procs : Request(p) \/ Enter(p) \/ Leave(p)

Spec ==
    /\ Init
    /\ [][Next]_pc
    /\ \A p \in Procs : SF_pc(Enter(p)) /\ WF_pc(Leave(p))

WeakSpec ==
    /\ Init
    /\ [][Next]_pc
    /\ \A p \in Procs : WF_pc(Enter(p)) /\ WF_pc(Leave(p))

MutualExclusion == ~(pc[1] = "critical" /\ pc[2] = "critical")

NoStarvation == \A p \in Procs : (pc[p] = "waiting") ~> (pc[p] = "critical")
====
