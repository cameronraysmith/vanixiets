/-
  Limit.lean — the idealized type system underneath `limit.py`.

  The four runtime `# STATIC-GAP:` comments of the Python file — invariants it
  can enforce only dynamically — are here promoted to *typed, machine-checked*
  structure (Lean 4 core; no Mathlib):

    STATIC GAP 1  graded modality   the grade lives IN THE TYPE:   Prog S g α
    STATIC GAP 2  dependent decide   event type DEPENDS on command: Moved r  (moveOf)
    STATIC GAP 3  exhaustiveness     evolve is total; the impossible case CANNOT be written
    STATIC GAP 4  static effect row   programs are indexed by the signature S : Sig

  Where grading stops (not a fifth gap): a run whose number of operations depends
  on the answers it gets has no grade that can stand in its type (§6).

  Lean 4 core, no Mathlib; `lake build` checks it.
-/

namespace Limit

/-! ## 0.  Effect grade — an ordered commutative monoid (in the type), not a semiring.
    A grade here is exact and never weakened to a larger bound, so its order is equality. -/
structure Grade where
  draws : Nat
  steps : Nat
deriving Repr, DecidableEq

instance : Add Grade := ⟨fun a b => ⟨a.draws + b.draws, a.steps + b.steps⟩⟩
instance : Zero Grade := ⟨⟨0, 0⟩⟩

@[simp] theorem Grade.zero_def : (0 : Grade) = ⟨0, 0⟩ := rfl
@[simp] theorem Grade.add_def (a b : Grade) :
    a + b = ⟨a.draws + b.draws, a.steps + b.steps⟩ := rfl

-- The monoid laws are routine Nat facts; the grade composes lawfully, which is
-- the ONLY reason tracking it in the type is sound rather than decorative.
example (a : Grade)     : (0 : Grade) + a = a               := by simp
example (a : Grade)     : a + (0 : Grade) = a               := by simp
example (a b c : Grade) : (a + b) + c = a + (b + c)         := by simp [Nat.add_assoc]

/-! ## 1.  STATIC GAP 4 — the effect ROW as a first-class signature, and its sum. -/

structure Sig where
  Op   : Type
  Ret  : Op → Type          -- the return type of each operation (its arity)
  cost : Op → Grade         -- the grade each operation contributes

-- Rows compose as the COPRODUCT of theories — `Prog (A.sum B)` is row-polymorphic
-- in the precise sense that effect systems mean by an open row.
def Sig.sum (A B : Sig) : Sig where
  Op   := A.Op ⊕ B.Op
  Ret  := fun | .inl a => A.Ret a | .inr b => B.Ret b
  cost := fun | .inl a => A.cost a | .inr b => B.cost b

/-! ## 2.  STATIC GAP 1 — the graded free monad: a program carries its grade in its type.

    `Prog S g α` is a program over signature `S`, of GRADE `g`, returning `α`.
    Each operation adds its cost to the index; `pure` adds nothing. This is the
    free (inspectable) encoding, with the grade tracked statically by construction.
    The continuation has ONE grade for every answer, so a program that does more
    work for one answer than for another cannot be written here; see §6. -/

inductive Prog (S : Sig) : Grade → Type → Type 1 where
  | pure {α} : α → Prog S 0 α
  | op   {α} {g : Grade} (o : S.Op) (k : S.Ret o → Prog S g α) :
        Prog S (S.cost o + g) α

/-- A handler gives every operation its meaning. It is the *capability interface*
    made concrete — NOT a monad-transformer stack. -/
structure Handler (S : Sig) where
  answer : (o : S.Op) → S.Ret o

/-- Running is parametric in the handler: the SAME `Prog` runs under ANY handler.
    Because the grade is already in the type, the runtime need NOT accumulate it.
    Every program is a finite tree, so `run` is total by structural recursion. -/
def run {S : Sig} {α : Type} (h : Handler S) : {g : Grade} → Prog S g α → α
  | _, .pure a => a
  | _, .op o k => run h (k (h.answer o))

/-! ### The concrete row: one effect, `draw : () ⇒ Float`, of grade ⟨1,0⟩. -/

inductive DrawOp where | unif
deriving Repr

def draws : Sig where
  Op   := DrawOp
  Ret  := fun _ => Float
  cost := fun _ => ⟨1, 0⟩

/-- One draw. Its grade ⟨1,0⟩ is forced by the type, not asserted. -/
def draw : Prog draws ⟨1, 0⟩ Float :=
  .op DrawOp.unif (fun u => .pure u)

/-! ## 3.  STATIC GAP 2 — the move event is INDEXED by the reaction it came from.
    A `birth` command can produce ONLY `born`; a `death` ONLY `died`. The wrong
    pairing is not a runtime error — it is unrepresentable. -/

inductive Reaction where | birth | death
deriving Repr, DecidableEq, Inhabited

inductive Moved : Reaction → Type where
  | born : Moved .birth
  | died : Moved .death

/-- The dependent decision function. Its return type `Moved r` is the proof
    obligation `limit.py` could only leave as a comment: this code DOES NOT
    COMPILE if `.birth ↦ .died`. (Try it: `| .birth => .died` is a type error.) -/
def moveOf : (r : Reaction) → Moved r
  | .birth => .born
  | .death => .died

example : Moved .birth := .born      -- accepted
-- example : Moved .birth := .died   -- REJECTED BY TYPING (the gap, closed)

/-! ### State, parameters, command, and the effectful step `propose`. -/

structure State where
  n    : Nat        -- STATIC-GAP-adjacent: counts are Nat, so n ≥ 0 holds BY TYPING
  t    : Float
  area : Float
deriving Repr

structure Params where
  lam : Float       -- the rate parameter inferred in §7
  mu  : Float

structure Command where
  dt  : Float
  rxn : Reaction
deriving Repr, Inhabited

def mkCommand (s : State) (p : Params) (u1 u2 : Float) : Command :=
  let birth := p.lam
  let death := p.mu * s.n.toFloat
  let total := birth + death
  let dt    := (- Float.log (1.0 - u1)) / total      -- Exp(total) waiting time
  let rxn   := if u2 * total < birth then Reaction.birth else Reaction.death
  ⟨dt, rxn⟩

/-- One step proposes a command, and its TYPE records that doing so costs exactly
    two draws — grade ⟨2,0⟩, statically. -/
def propose (s : State) (p : Params) : Prog draws ⟨2, 0⟩ Command :=
  Prog.op DrawOp.unif fun u1 =>
    (Prog.op DrawOp.unif fun u2 => Prog.pure (mkCommand s p u1 u2)
      : Prog draws ⟨1, 0⟩ Command)

/-! ## 4.  STATIC GAP 3 — the decide/evolve pair is TOTAL; no `AssertionError` exists. -/

inductive Event where
  | dwelt (dt : Float) (n : Nat)
  | moved {r : Reaction} (m : Moved r)      -- carries the dependent move
  | halted

/-- decide : the readout leg (command ↦ events). The move comes from `moveOf`, which is
    typed by the command's reaction; the result type `List Event` alone would not reject
    a wrong one. -/
def decideBD (horizon : Float) (s : State) (c : Command) : List Event :=
  if s.t + c.dt ≥ horizon then
    [Event.dwelt (horizon - s.t) s.n, Event.halted]
  else
    [Event.dwelt c.dt s.n, Event.moved (moveOf c.rxn)]

/-- evolve : the update leg, folded over the log. Exhaustive over `Event`. The `moved`
    constructor only admits `born`/`died`, so every case is covered with NO
    catch-all and NO unreachable branch — the Python `raise AssertionError` of
    `limit.py` is, here, not a line you are permitted to write. -/
def evolveBD (s : State) (e : Event) : State :=
  match e with
  | .dwelt dt n => { s with t := s.t + dt, area := s.area + n.toFloat * dt }
  | .moved .born => { s with n := s.n + 1 }
  | .moved .died => { s with n := s.n - 1 }   -- `Nat` stops at 0; to forbid a death at 0, index `died` by 0 < n
  | .halted => s

/-- The Decider as an explicit pair: decide (readout leg) and evolve (update leg). -/
structure Decider (Cmd Ev St : Type) where
  decide : St → Cmd → List Ev
  evolve : St → Ev → St

def bdDecider (horizon : Float) : Decider Command Event State where
  decide := decideBD horizon
  evolve := evolveBD

/-! ## 5.  A read model whose parts can be merged is a monoid homomorphism.

    The fold respects concatenation, for ANY monoid: associativity and a unit are
    all the proof uses. (The model time is a Float; the summary counts in Nat,
    because IEEE Float addition is not associative, and a rollup in Float gives
    different results for different shards.) -/

class ExactMonoid (M : Type) where
  e        : M
  op       : M → M → M
  op_assoc : ∀ a b c, op (op a b) c = op a (op b c)
  e_op     : ∀ a, op e a = a
  op_e     : ∀ a, op a e = a

def fmap {M} [ExactMonoid M] (f : Event → M) : List Event → M
  | []      => ExactMonoid.e
  | x :: xs => ExactMonoid.op (f x) (fmap f xs)

/-- The homomorphism law, by induction on the first log. -/
theorem fmap_hom {M} [ExactMonoid M] (f : Event → M) (xs ys : List Event) :
    fmap f (xs ++ ys) = ExactMonoid.op (fmap f xs) (fmap f ys) := by
  induction xs with
  | nil => simp [fmap, ExactMonoid.e_op]
  | cons x xs ih => simp [fmap, ih, ExactMonoid.op_assoc]

structure Summary where
  ticks : Nat
  mass  : Nat
deriving Repr

instance : ExactMonoid Summary where
  e        := ⟨0, 0⟩
  op a b   := ⟨a.ticks + b.ticks, a.mass + b.mass⟩
  op_assoc a b c := by cases a; cases b; cases c; simp [Nat.add_assoc]
  e_op a := by cases a; simp
  op_e a := by cases a; simp

def obs : Event → Summary
  | .dwelt _dt n => ⟨1, n⟩        -- idealized read: one tick, n units of mass
  | _            => ⟨0, 0⟩

def project : List Event → Summary := fmap obs

/-- The concrete corollary: the write-stream read model is a homomorphism. -/
theorem project_hom (xs ys : List Event) :
    project (xs ++ ys) = ExactMonoid.op (project xs) (project ys) :=
  fmap_hom obs xs ys

/-! ## 6.  Where grading stops.

    A single step has the static grade ⟨2,0⟩ (`propose`). The full simulation
    draws until the horizon is reached, so the number of draws depends on the
    values drawn. Such a program has no grade that holds for every handler, and
    `Σ g, Prog S g α` does not describe it either: that type fixes one `g` before
    the first answer. What remains is an ungraded program, whose grade is known
    only of a run under a handler. -/

/-- A program without a grade in its type. -/
inductive Free (S : Sig) (α : Type) : Type where
  | pure : α → Free S α
  | op   : (o : S.Op) → (S.Ret o → Free S α) → Free S α

/-- The grade of ONE run: it exists for each handler, and may differ between them. -/
def Free.gradeOf {S : Sig} {α : Type} (h : Handler S) : Free S α → Grade
  | .pure _ => 0
  | .op o k => S.cost o + (k (h.answer o)).gradeOf h

/-- Forget the grade in the type. -/
def Prog.forget {S : Sig} {α : Type} : {g : Grade} → Prog S g α → Free S α
  | _, .pure a => .pure a
  | _, .op o k => .op o (fun r => (k r).forget)

/-- A static grade is honest: every run, under every handler, costs exactly that. -/
theorem forget_grade {S : Sig} {α : Type} (h : Handler S) :
    {g : Grade} → (p : Prog S g α) → p.forget.gradeOf h = g
  | _, .pure _ => rfl
  | _, .op o k => by
      simp only [Prog.forget, Free.gradeOf]
      rw [forget_grade h (k (h.answer o))]

/-- One operation, a coin, of grade ⟨1,0⟩. -/
def coin : Sig where
  Op   := Unit
  Ret  := fun _ => Bool
  cost := fun _ => ⟨1, 0⟩

/-- Toss once, and once more only after heads. -/
def tossAgain : Free coin Unit :=
  .op () fun | true => .op () fun _ => .pure () | false => .pure ()

/-- No graded program is this one, whatever grade is chosen. -/
theorem tossAgain_has_no_static_grade :
    ¬ ∃ (g : Grade) (p : Prog coin g Unit), p.forget = tossAgain := by
  intro ⟨g, p, hp⟩
  have heads := forget_grade ⟨fun _ => true⟩ p
  have tails := forget_grade ⟨fun _ => false⟩ p
  rw [hp] at heads tails
  have h : (⟨2, 0⟩ : Grade) = ⟨1, 0⟩ := heads.trans tails.symm
  exact absurd h (by decide)

/-! ## 7.  It runs: a typed graded program, discharged by a handler. -/

def constHalf : Handler draws where
  answer := fun _ => (0.5 : Float)

#check @draw      -- draw    : Prog draws ⟨1, 0⟩ Float
#check @propose   -- propose : State → Params → Prog draws ⟨2, 0⟩ Command
#eval run constHalf (propose ⟨0, 0.0, 0.0⟩ ⟨4.0, 1.0⟩)   -- a Command, computed

end Limit
