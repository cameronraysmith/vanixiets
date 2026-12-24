# What each source supports

Use this page before citing one of these works for a claim.
Several are easily cited for more than they show.
Benveniste, Goguen and Burstall, and Sannella and Tarlecki were checked against secondary literature; no work was checked page by page.
A remark says where something was checked in the text itself.

| Source | Supports | Does not support |
|---|---|---|
| Carette, Kiselyov and Shan, *Finally Tagless, Partially Evaluated*, 2009 | Programs over an abstract carrier, with the meaning chosen by the interpreter | That mtl and finally-tagless are the same; the complaints about transformer stacks |
| Swierstra, *Data Types à la Carte*, 2008 | Programs as data over a sum of signatures | |
| Plotkin and Pretnar, *Handlers of Algebraic Effects*, 2009 | Handlers as interpreters of an effect signature | |
| Hyland, Plotkin and Power, *Combining Effects: Sum and Tensor*, 2006 | A row of effects as a sum of theories | |
| Wu, Schrijvers and Hinze, *Effect Handlers in Scope*, 2014; Bach Poulsen and van der Rest, *Hefty Algebras*, 2023 | Operations that take computations | The unified calculus |
| Katsumata, *Parametric Effect Monads and Semantics of Effect Systems*, 2014 | An effect grade over an ordered monoid | Coeffects |
| Petricek, Orchard and Mycroft, *Coeffects*, 2014; McBride, *I Got Plenty o' Nuttin'*, 2016; Atkey, *Syntax and Semantics of Quantitative Type Theory*, 2018 | Usage graded over a semiring | Dependent types or exhaustiveness as such; the unified calculus |
| Moon, Eades and Orchard, *Graded Modal Dependent Type Theory*, 2021 | Grades together with dependent types | The unified calculus |
| Gaboardi and others, *Combining Effects and Coeffects via Grading*, 2016 | A graded distributive law between the two | An adjunction or a self-dual modality between them; effect rows, dependent types or exhaustiveness |
| Gratzer, Kavvos, Nuyts and Birkedal, *Multimodal Dependent Type Theory*, 2020 | Several modalities in one theory | Effects and coeffects as one adjunction inside it |
| Levy, *Call-by-Push-Value*, 2004 | Values and computations as an adjunction `F ⊣ U` | |
| Lawvere, *Functorial Semantics of Algebraic Theories*, 1963 | Syntax as the initial object, models as functors | "Every small language is an adjunction"; the existence of the unified calculus |
| Cousot and Cousot, *Abstract Interpretation*, 1977 | Best abstractions as Galois connections | That every abstraction has one; the heuristic of factoring every concern through an adjunction |
| Benveniste and others, *Contracts for System Design*, 2018 | Contracts, refinement, composition, conjunction. That these are defined on saturated contracts was checked in the text | That a component keeps its guarantee |
| Goguen and Burstall, *Institutions*, 1992; Sannella and Tarlecki, *Foundations of Algebraic Specification and Formal Software Development*, 2012 | Satisfaction that does not depend on notation; refinement between specifications | A correct translation between any two real tools |
| Chassaing, *Functional Event Sourcing Decider*, 2021 | The names and types of `decide` and `evolve` | Any algebra of the Decider |
| Myers, *Categorical Systems Theory* (draft) | A Moore machine as a lens from states to its interface; checked in the text | A statement about the Decider, which it does not mention as far as checked |
| Capucci, Gavranović, Hedges and Rischel, *Towards Foundations of Categorical Cybernetics*, 2021; Rutten, *Universal Coalgebra*, 2000; Pickering, Gibbons and Wu, *Profunctor Optics*, 2017 | Background | A Decider as a lens, an optic or a parametrized map |

Without a source that proves them:

- That mtl's constraints follow the finally-tagless pattern is common knowledge among library authors and not a theorem.
- "Factor every concern through an adjunction" is a heuristic of this skill.
- The unified calculus, and that its syntax would be initial, are conjectures of this skill.
