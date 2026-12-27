# The laws of regulated contract refinement

Read this to find which law a check serves, or the one skill that states a law in full.
Each law is stated in full, with its conditions and its test, in the skill named in its row; this page gives each in one line and says where it stands.

One relation is the root, refinement: whoever stands below keeps what the one above has promised.
Three of the laws are that relation, three carry it over to data, four permit a cheaper computation once a property is shown, and one is about the evidence.

## The relation, with its two ends

| Law | What it says | Stated in |
|---|---|---|
| L2, contracts | A contract may replace another when it assumes no more and, under the old assumption, guarantees no less: `A ⇒ A′` and `A ∧ G′ ⇒ G` | `preferences-theoretical-foundations`, `references/assume-guarantee-contracts.md` |
| L1, world | What is assumed about the world, together with the specification, gives what is required: `W ∧ S ⇒ R` | `preferences-requirements-engineering` |
| L3, behaviour | For every input the contract's assumption allows, the program's result is among those the specification permits: `A x → P x ∈ S x` | [`../SKILL.md`](../SKILL.md#compare-from-the-first-commit) |

L1 has the form of L2, between "the specification holds in this world" and "the requirement holds in this world".
It stands apart because of its evidence: it speaks of the world, so no program can check it.

## The same for data

| Law | What it says | Stated in |
|---|---|---|
| L4, representation | Every value reads back as itself: `abs (rep d) = some d` | [`../SKILL.md`](../SKILL.md#stored-data), check 1 |
| L5, operations | What the store computes on a stored value is what the specification computes on the value it stands for: if `abs r = some d` then `abs (op_R r) = some (op_D d)` | [`../SKILL.md`](../SKILL.md#stored-data), check 3 |
| L6, evolution | When a type changes, the operations that are kept give the same before and after the function `m` from old values to new ones: `m ∘ f = f′ ∘ m` | [`../SKILL.md`](../SKILL.md#stored-data), check 4; the test on a migrated table is in `preferences-schema-versioning` |

L5 alone holds for a store that keeps nothing, so it says something only together with L4.
`abs` gives nothing for a stored value that breaks the type's rules, so L5 also says that every operation keeps them; a refusal counts as a result.
L6 compares two contracts of which neither refines the other: the new one chooses what an old value means, and the law says only that the kept operations respect that choice.

## A licence to compute it another way

The simple computation is the definition.
Each of these laws names a property that is shown first; after that a cheaper or repeated run may stand for the simple one.

| Law | The licence | What has to be shown | Stated in |
|---|---|---|---|
| L7, change | Update a result instead of computing it again | The update gives what the full computation gives: `f (x + Δ) = f x + f_Δ (x, Δ)` | `preferences-workflow-orchestration-algebra`, `03-fp-discipline-and-enforcement.md` |
| L8, parts | Split the work | The function of the whole is the combination of the functions of its parts, and of nothing the neutral value: `f (x · y) = f x ⊗ f y` | `preferences-theoretical-foundations`, rules 3 and 4 |
| L9, retry | Deliver or run again | A message's key is recorded in the same step as its effect and kept as long as a repeat can arrive; once it is accepted, the message changes nothing, whatever came between | `preferences-distributed-systems`, "Repeated messages" |
| L10, rebuild | Use a stored result again | The key is complete: whether a result is one that the contract allows depends on nothing outside the contract, the versions of the code, its toolchain and the inputs, the parameters and the seed | `preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md` |

L8 is a property of the definition itself, which many functions lack, a median for one; it is tested before the work is split.
L9 is more than "twice is the same as once": a repeat that arrives after another write must not bring the old value back.
L10 does not ask that the program give the same result twice, only that nothing outside the key decides whether the result is allowed.

## How sure we are

| Law | What it says | Stated in |
|---|---|---|
| L11, evidence | If one part holds with probability at least `p₁` and another with at least `p₂`, both hold with at least `p₁ + p₂ − 1`; how far that statement is trusted depends on whether the two pieces of evidence share data | `preferences-validation-assurance`, "Evidence for two parts together" |

L11 is no refinement.
It says how far the evidence for the laws above reaches when it is not a proof.

## Rules that join them

| Rule | Stated in |
|---|---|
| Every fact has one authority; everything else is derived from it or checked against it | `spec-anchored-architecture`; for data that several services hold, `preferences-distributed-systems` |
| A fact that cannot be computed again is kept, unless a duty to delete goes before; a result that can be is recorded with its key and may be deleted | `preferences-data-modeling`, "Checking and changing data" |
| The simple version is the definition, and a fast version must agree with it | [`../SKILL.md`](../SKILL.md#stored-data) |
| What a store cannot refuse needs a named check | [`../SKILL.md`](../SKILL.md#stored-data), check 2 |
| Behaviour is written on both sides and compared; generating one side from the other shows nothing | [`../SKILL.md`](../SKILL.md) |
| The table is written first and the ledger second, and readers trust only versions the ledger names | `preferences-workflow-orchestration-algebra`, `04-durable-workflows-and-ledger.md` |
| Record which data each piece of evidence used | `preferences-validation-assurance`, "Evidence for two parts together" |

## What the laws do not number

Four subjects have rules of their own and no law here:

- which states and operations exist, and the laws of each algebra: `preferences-domain-modeling`, `preferences-algebraic-data-types`;
- whether a design survives every order of events: `design-model-checking`;
- who may do what: a policy that permits or forbids, checked by tests of the policy;
- whether every clause has a check that can fail: `preferences-compositional-continuous-verification`.

The first of these is the method of functional domain modeling, whose one home is `preferences-domain-modeling`.
`preferences-data-modeling`, "What no law settles", names what remains of work with data when the laws are met.
Which tool serves each law is in `preferred-stack`.

## Sources

The laws are stated in our own words, and none is a quotation.

- L1: Gunter, Gunter, Jackson and Zave, "A Reference Model for Requirements and Specifications", 2000.
- L2: Benveniste and others, *Contracts for System Design*, 2018.
- L4 and L5: Hoare, "Proof of Correctness of Data Representations", 1972; Oliveira, "Transforming Data by Calculation", 2008.
- L6: Cunha, Oliveira and Visser, "Type-safe Two-level Data Transformation", 2006, which states L4 for a change of format; L6 follows for an operation that is carried over by the conversions, and is tested for one that is written anew.
- L7: Budiu and others, "DBSP: Automatic Incremental View Maintenance for Rich Query Languages", 2023, which defines the update over streams of changes.
- L10: Mokhov, Mitchell and Peyton Jones, "Build Systems à la Carte", 2018, which records a hash for each dependency; the single key over everything is our form.
- L11: Vin and others, "ScenicProver", 2025, for the bound on the probability and for independent evidence.
