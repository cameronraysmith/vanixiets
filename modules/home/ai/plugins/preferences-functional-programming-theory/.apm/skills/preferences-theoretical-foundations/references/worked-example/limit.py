#!/usr/bin/env -S uv run --script
"""
limit.py  —  the program that Limit.lean specifies, with its guarantees checked at run time.

Concrete objective:
Recover the posterior over the immigration rate lambda of a stochastic
immigration-death process  (  * --lambda-->  X  ,  X --mu*n--> *  )
from a single observed summary statistic, by Approximate Bayesian
Computation over an exactly-simulated (Gillespie/SSA) likelihood.

With mu = 1 the process is Poisson-stationary with mean lambda, so the
recovered posterior must concentrate near the truth — which lets the
program CHECK that it actually did inference, not theatre.

Why this file:
Every construction the program depends on appears once, is executed, and is
labelled with the abstraction it instantiates.  Where Python can enforce an
invariant only at runtime that a richer type system would enforce statically,
the point is marked `# STATIC-GAP:` — read it as "checked dynamically here;
static in Limit.lean."  These are four concrete expressiveness gaps (graded
modalities, dependent contexts, exhaustiveness, static effect rows), not a
defect of the program.
"""
# /// script
# requires-python = ">=3.10"
# dependencies = []
# ///
from __future__ import annotations
import math, random, statistics
from dataclasses import dataclass, field, replace
from typing import Callable, Iterable, Iterator, Protocol, TypeVar

# ===========================================================================
# 0.  GRADE  —  a commutative monoid, ordered by equality (grades are exact).
#     This is the *effect grade*: "what this computation did to the world,"
#     here measured as randomness consumed.  It composes lawfully (assoc +
#     unit) so the handler can ACCUMULATE it; that lawfulness is the only
#     reason grading is sound rather than decorative.
#     STATIC-GAP: enforced dynamically here; in Limit.lean this grade is a
#     TYPE-LEVEL index — a graded modality  <Grade> a  — checked statically.
#     Python tracks it as a runtime value, so the grade is observed, not proven.
# ===========================================================================
@dataclass(frozen=True)
class Grade:
    draws: int = 0       # uniforms consumed (the effect)
    steps: int = 0       # reactions fired   (the work)
    def __add__(self, o: "Grade") -> "Grade":          # the monoid operation
        return Grade(self.draws + o.draws, self.steps + o.steps)
UNIT = Grade()                                          # the monoid unit

# ===========================================================================
# 1.  EFFECT SIGNATURE  —  a capability interface, NOT a monad stack.
#     A program is a generator that YIELDS requests; a *handler* discharges
#     them.  A generator can be resumed once per request, so this runs handlers
#     that answer once; it cannot run one that resumes a program several times.
#     `Draw` also DEMANDS a randomness capability of its context: a coeffect.  Its
#     grade, over an ordered semiring, would be a second index; it is not tracked here.
# ===========================================================================
class Draw:  ...                       # request: a uniform in [0,1)
Effect = Draw
Eff = Iterator                         # an effectful program is Iterator[Effect] returning a value
# STATIC-GAP: which effects a program uses is not in this type; in Limit.lean the signature is.

class Handler(Protocol):               # the interface every interpreter satisfies
    grade: Grade
    def __call__(self, req: Effect) -> float: ...

def run(prog: Eff, h: Handler):
    """Answer each request of the program with the handler.
    The SAME program runs under ANY handler."""
    try:
        req = next(prog)
        while True:
            req = prog.send(h(req))
    except StopIteration as stop:
        return stop.value

class Stochastic:                      # interpreter 1: real entropy; records a tape
    def __init__(self, rng: random.Random):
        self.rng, self.grade, self.tape = rng, UNIT, []
    def __call__(self, _req: Effect) -> float:
        u = self.rng.random(); self.tape.append(u)
        self.grade = self.grade + Grade(draws=1)
        return u

class Replay:                          # interpreter 2: a pure mock; replays a tape
    def __init__(self, tape: list[float]):
        self.it, self.grade = iter(tape), UNIT
        self.steps_seen = 0
    def __call__(self, _req: Effect) -> float:
        self.grade = self.grade + Grade(draws=1)
        return next(self.it)
# §6 checks on one run that replaying a recorded tape gives the identical events.

# ===========================================================================
# 2.  DECIDER  —  decide (readout leg) and evolve (update leg).
#     state ⊗ command --decide--> [event]     (readout leg)
#     state ⊗ event   --evolve--> state       (update leg: the fold)
#     State is rebuilt only by folding evolve over the event log.
#     `params` are the model's rates; ABC in §7 infers lambda from data.
# ===========================================================================
@dataclass(frozen=True)
class Params: lam: float; mu: float                       # the model parameters

@dataclass(frozen=True)
class State:                                              # the write model
    n: int = 0; t: float = 0.0; area: float = 0.0; done: bool = False

@dataclass(frozen=True)
class Command: dt: float; reaction: str                   # proposed transition

# events — the immutable facts; the log of these IS the source of truth
@dataclass(frozen=True)
class Dwelt: dt: float; n: int                            # spent dt holding count n
@dataclass(frozen=True)
class Born:  ...
@dataclass(frozen=True)
class Died:  ...
@dataclass(frozen=True)
class Halted: ...
Event = Dwelt | Born | Died | Halted

def decide(s: State, c: Command, horizon: float) -> list[Event]:
    # STATIC-GAP: in Limit.lean the move comes from `moveOf`, whose RETURN TYPE
    # depends on the reaction (a birth cannot yield a Died).  Python erases that obligation.
    if s.t + c.dt >= horizon:
        return [Dwelt(horizon - s.t, s.n), Halted()]
    return [Dwelt(c.dt, s.n), Born() if c.reaction == "birth" else Died()]

def evolve(s: State, e: Event) -> State:                  # the fold over events
    if isinstance(e, Dwelt):  return replace(s, t=s.t + e.dt, area=s.area + e.n * e.dt)
    if isinstance(e, Born):   return replace(s, n=s.n + 1)
    if isinstance(e, Died):   return replace(s, n=s.n - 1)
    if isinstance(e, Halted): return replace(s, done=True)
    raise AssertionError("non-exhaustive")               # STATIC-GAP: a runtime guard; unreachable BY TYPING in Limit.lean

# ===========================================================================
# 3.  THE STEP  —  propose the next command from the state.
#     This is the effectful part: it DEMANDS randomness (Draw)
#     and PRODUCES the next command.  Rates are read from current state, so
#     state feeds the proposal; the generator is just the wiring.
# ===========================================================================
def propose(s: State, p: Params) -> Eff:
    birth = p.lam
    death = p.mu * s.n
    total = birth + death                                # total > 0 since lam > 0
    u1: float = yield Draw()
    dt = -math.log1p(-u1) / total                        # Exp(total) waiting time
    u2: float = yield Draw()
    reaction = "birth" if u2 * total < birth else "death"
    return Command(dt, reaction)

# ===========================================================================
# 4.  THE DRIVER  —  repeat propose, decide, evolve into one trajectory,
#     emitting an EVENT-SOURCED LOG, the single committed stream from which
#     BOTH the write model (by fold, §2) and every read model (§5) are
#     derived.
# ===========================================================================
def trajectory(p: Params, horizon: float, h: Handler) -> tuple[list[Event], State]:
    s, log = State(), []
    while not s.done:
        cmd = run(propose(s, p), h)                      # one effectful step
        if isinstance(h, (Stochastic, Replay)):
            h.grade = h.grade + Grade(steps=1)
        for e in decide(s, cmd, horizon):                # readout: cmd -> events
            log.append(e)                                # append-only event store
            s = evolve(s, e)                             # fold: events -> state
    return log, s

# ===========================================================================
# 5.  READ MODEL  —  a fold into summaries that can be merged:
#         project(xs ++ ys) == project(xs) + project(ys)
#     Here it holds only up to rounding, because the summary adds floats, whose
#     addition is not associative.  A rollup that must agree across shards counts
#     in integers or fixed-point decimals instead; Limit.lean counts in Nat.
# ===========================================================================
@dataclass(frozen=True)
class Summary:                                            # a monoid up to rounding
    time: float = 0.0; integral: float = 0.0             # ∫ over the trace
    def __add__(self, o: "Summary") -> "Summary":        # merge two summaries
        return Summary(self.time + o.time, self.integral + o.integral)
    @property
    def mean_count(self) -> float:                        # the observable we read out
        return self.integral / self.time if self.time else 0.0
S_UNIT = Summary()

def project(log: Iterable[Event]) -> Summary:            # a monoid homomorphism, up to float rounding
    acc = S_UNIT
    for e in log:
        if isinstance(e, Dwelt):
            acc = acc + Summary(time=e.dt, integral=e.n * e.dt)
    return acc

# ===========================================================================
# 6.  LAWS  —  checked at import, on one log and one split each.
# ===========================================================================
def _check_laws() -> None:
    rng = random.Random(1)
    p = Params(lam=3.0, mu=1.0)
    log, s = trajectory(p, horizon=20.0, h=Stochastic(rng))

    # (a) projection is a monoid homomorphism, up to rounding
    k = len(log) // 2
    whole, parts = project(log), project(log[:k]) + project(log[k:])
    assert math.isclose(whole.time, parts.time) and \
           math.isclose(whole.integral, parts.integral), "projection not a monoid homomorphism"

    # (b) the read model agrees with the write model — two folds of one
    #     stream must agree:  ∫n dt from §2's fold == §5's projection
    assert math.isclose(s.area, project(log).integral), "write/read divergence"

    # (c) determinism under replay  (Replay after Stochastic)
    h1 = Stochastic(random.Random(7)); log1, _ = trajectory(p, 20.0, h1)
    h2 = Replay(h1.tape);  log2, _ = trajectory(p, 20.0, h2)
    assert log1 == log2, "interpreter parametricity violated"
    # and the grade observed by both interpreters is identical:
    assert h1.grade == h2.grade, "grade not interpreter-invariant"
_check_laws()

# ===========================================================================
# 7.  THE OBJECTIVE  —  ABC posterior over the rate parameter lambda.
#     The whole stack above is the simulator; here we do the science:
#     observe one summary, then infer the rate that produced it.
# ===========================================================================
def summarize(p: Params, horizon: float, rng: random.Random) -> tuple[float, Grade]:
    h = Stochastic(rng)
    log, _ = trajectory(p, horizon, h)
    return project(log).mean_count, h.grade

def abc_posterior(observed: float, *, horizon: float, prior: tuple[float, float],
                  n_samples: int, eps: float, rng: random.Random) -> tuple[list[float], Grade]:
    lo, hi = prior
    accepted: list[float] = []
    budget = UNIT                                        # accumulate the effect grade
    while len(accepted) < n_samples:
        lam = rng.uniform(lo, hi)                        # draw from the prior over lambda
        stat, g = summarize(Params(lam, mu=1.0), horizon, rng)
        budget = budget + g
        if abs(stat - observed) < eps:                  # the ABC acceptance kernel
            accepted.append(lam)
    return accepted, budget

def main() -> None:
    rng = random.Random(20260620)
    TRUE_LAM, HORIZON = 4.0, 60.0

    # Generate the single observation from ground truth.
    observed, _ = summarize(Params(TRUE_LAM, mu=1.0), HORIZON, rng)

    # Infer.
    post, budget = abc_posterior(
        observed, horizon=HORIZON, prior=(0.5, 8.0),
        n_samples=400, eps=0.30, rng=rng)

    post.sort()
    mean = statistics.fmean(post)
    lo90, hi90 = post[int(0.05 * len(post))], post[int(0.95 * len(post))]

    print(f"objective      : posterior over immigration rate  λ   (μ = 1)")
    print(f"ground truth   : λ* = {TRUE_LAM}")
    print(f"observed summ. : ⟨n⟩ = {observed:.3f}   (stationary mean ≈ λ)")
    print(f"posterior mean : λ̂  = {mean:.3f}")
    print(f"posterior 90%  : [{lo90:.3f}, {hi90:.3f}]")
    print(f"recovered      : {'YES' if lo90 <= TRUE_LAM <= hi90 else 'no'}"
          f"  (truth inside 90% credible interval)")
    print(f"effect grade   : {budget.draws} uniforms over {budget.steps} reactions")
    print(f"               : (counted at run time; a whole run has no static grade, Limit.lean §6)")

if __name__ == "__main__":
    main()
