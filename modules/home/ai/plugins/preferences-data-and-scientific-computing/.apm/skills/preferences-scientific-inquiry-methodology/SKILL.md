---
name: preferences-scientific-inquiry-methodology
description: >
  Philosophical and methodological framework for scientific inquiry grounded in
  Peircean pragmatism, effective theory construction, and principled iterative
  model building. Load when reasoning about scientific methodology, model
  construction and criticism, evidential standards, or the relationship between
  mechanistic understanding and statistical modeling.
---

# Scientific inquiry methodology

Every scientific model is an effective theory: it leaves out what does not matter at its scale, and it is judged inside its stated domain.
So the question is never whether a model is true, but at what scale and under what conditions its predictions could have failed and did not.
The method is Peirce's cycle: a surprise suggests a hypothesis (abduction), its consequences are derived (deduction) and tested (induction), and a failed test leads to a principled expansion and not to a patch.

## What counts as evidence

- **Severity (Mayo).** Data support a claim only if the test would probably have come out differently were the claim false.
  Fitting data that were already known is not support by itself.
- **An explanation built after the fact has no severity until it is tested** on a prediction that competing explanations do not make.
- **Report the analyses that were tried**, not only the one that worked; a comparison chosen because it came out significant is not a test.
- **Confidence comes from several checks with independent weaknesses**, not from one decisive check.
- **An expansion must predict something new.**
  One that only accommodates known facts is ad hoc (degenerating, in Lakatos's sense).
- **Simulation under perturbation is stronger evidence for a mechanism than fit**, because a flexible model can fit without any mechanistic content.

## Consistency before simplicity

Consistency with the observations in the stated domain, and mathematical consistency, take precedence over simplicity, elegance and parsimony.
A model includes all terms of a given order that its symmetries allow, unless there is an explicit reason to leave one out.
Dropping some terms of an order and keeping others is not a simplification: it introduces artificial structure.
In the same way a prior agrees with all known domain expertise, not only with the part that gives convenient posteriors.

## The iterative methodology

`preferences-scalable-probabilistic-modeling-workflow` carries out these stages for models defined by a simulator, and has the checks and thresholds in detail.

1. **Write down the aspirational model first**: every systematic effect that could matter, whether or not it can be modelled.
   The gap to the current model supplies later expansions and tells which summary statistics to check.
2. **Build the simplest consistent model**: the dominant mechanisms at this scale, all leading-order terms, and priors that concentrate on the simpler configuration.
3. **Test it against domain expertise before any data**, with prior pushforward and prior predictive checks.
   Ask experts for thresholds between reasonable and extreme values, not for distributions; people reject implausible values better than they specify plausible ones.
4. **Test the computation** with simulation-based calibration, whatever the inference method.
   This tests the tool and not the science: a failure here is no evidence about the scientific hypothesis, and nothing downstream counts until it passes.
5. **Ask whether the data can answer the question**, from posterior z-scores and contraction over simulated data, before any claim about the model's adequacy.
6. **Compare retrodictions with the observations**, on summary statistics chosen for the gap found in stage 1.
   One deviating summary cannot tell a rare fluctuation from an inadequate model, because the data are used twice; look for a pattern across summaries that are sensitive to the same missing structure.
7. **Expand by the next most relevant effect and return to stage 3.**
   The expansion is nested: the old model is the new one with its added parameters at zero, and the priors on them concentrate there, so that the new structure shows only where the data demand it.

Stop when the retrodictions agree with the observations for every summary that matters to the question; new data, questions or precision reopen the cycle.

## What each kind of model can support

This ranks evidence for mechanistic claims, not usefulness or predictive skill.

| Tier | Model | Claims it supports |
|---|---|---|
| 1 | A coarse description derived from a finer one, with the approximation under control | How the scales relate, and the finer mechanism or at least its universality class |
| 2 | A mechanistic generative model posited at the scale of interest, with Bayesian inference, also amortized | Mechanism, with the risk that the posited model belongs to the wrong universality class |
| 3 | A phenomenological model with honest uncertainty, such as a hierarchical model or a Gaussian process | Statistical structure, not mechanism |
| 4 | A neural surrogate for the likelihood, solver or simulator of a mechanistic model | What the mechanistic model supports, once the surrogate is shown to be faithful |
| 5 | Pattern recognition without a generative process, such as a sequence-to-phenotype network or a foundation model | Regularities that suggest hypotheses |

The boundary that matters is before tier 5, and it does not depend on whether a neural network is used but on whether the network serves a stated model or replaces it.
A model flexible enough to fit any mapping gives no severe evidence for a mechanism, however good its fit.
Attention maps, attributions, feature importances and probes are explanations after the fact in the sense above: use them to propose a hypothesis, then state it as a model of tier 1 to 4 and test it.

Claim no more than the tier allows: no mechanism from a phenomenological model, and no causes from pattern recognition.

## Choosing an approach

| Question | Tiers |
|---|---|
| Mechanistic: what process produces this? | 1 where the finer description is known and coarse-graining is tractable, otherwise 2 |
| Structural: which parameters and interactions are present? | 2 or 3 |
| Predictive: what will happen? | 3 to 5, within the training distribution and with uncertainty stated; good prediction is not understanding |
| Exploratory: what might be going on? | 3 to 5, and a hypothesis found this way is evidence only after its own test |

- Not every question needs tier 1; many are answered best at tier 3.
- In a domain that is poorly understood, start with a flexible model and replace its parts by mechanistic ones as understanding grows.
- Amortized inference pays off when one model is applied to many observed datasets, not for one scarce dataset, where the effort belongs in the prior.
- Spend effort in this order: model construction and criticism, then the quality of the inference, then acceleration.
  Accelerating a misspecified model or a biased algorithm gives wrong answers faster.

`preferences-validation-assurance` applies severity to software tests, and `preferences-adaptive-planning` applies the cycle to planning.
