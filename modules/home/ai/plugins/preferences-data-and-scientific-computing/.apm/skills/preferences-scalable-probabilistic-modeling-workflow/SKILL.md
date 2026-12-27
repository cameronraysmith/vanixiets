---
name: preferences-scalable-probabilistic-modeling-workflow
description: >
  Principled Bayesian workflow for simulation-based inference on stochastic
  dynamical systems, extending Betancourt's iterative methodology with
  adaptations for implicit likelihoods and amortized neural posterior
  approximation. Load when doing simulation-based inference, stochastic
  dynamical systems modeling, amortized inference architecture design,
  or principled Bayesian workflow planning.
---

# Scalable probabilistic modeling workflow

This is the protocol for Bayesian inference when the model is a simulator whose likelihood cannot be evaluated.
It extends Betancourt's principled Bayesian workflow (<https://betanalpha.github.io/assets/case_studies/principled_bayesian_workflow.html>) in two directions: **[D]** marks what stochastic dynamical systems add, and **[A]** what amortized inference with a trained network adds.
`preferences-scientific-inquiry-methodology`, "The iterative methodology", has the general method and its reasons, and this skill carries it out for one kind of model.

Read [06-data-contract-and-diagnostic-reference.md](06-data-contract-and-diagnostic-reference.md) when you choose or read diagnostics, or store simulations, posteriors and results.

## Principles

- The likelihood is defined by the simulator: draw parameters, solve the dynamics, apply the observation model.
- The scientific content is entirely in the generative model; the inference network is a computational tool.
- Every modeling choice is testable, and a failure at any step sends you back to a particular earlier step.
- Amortization has a price: changing the model invalidates the simulations and the trained approximator.
- Both the model and the approximator are provisional.
  The workflow does not yield a correct model, only one that meets the needs of the given inferential task within the bounds of validated approximation quality.
- A failed computation is no evidence for or against the scientific hypothesis.
- Judge a model by its whole distribution, not by one best value.
  That two models cannot be told apart is a result of its own.

## The four questions

1. **Domain expertise consistency.**
   Are the dynamics, the noise model and all priors consistent with domain expertise? (Step 7)
2. **Computational faithfulness.**
   Does the method, whether MCMC, variational inference or a trained approximator, compute the posteriors of this model accurately? (Steps 10, 11a and 13)
3. **Inferential adequacy.**
   Will the inferences give enough information to answer the question behind the analysis? (Step 11)
4. **Model adequacy.**
   Is the model rich enough for the structure that matters to that question? (Step 14)

## Phase I: before the model, before the data

**Step 1: conceptual analysis.**
Tell the generative process in words: the latent variables, what drives them, how they are measured, and the inferential goals.
List every systematic effect that could in principle matter, also those you will not model yet.
The gap between this aspirational model and the working one supplies later expansions and tells which summary statistics to check.
**[D]** Include the state space, the kind of dynamics (ODE, SDE, jump process, PDE, agents), the driving noise, boundary and initial conditions, and the resolution of the observations.

**Step 2: define the observational space.**
State the components, their structure in time or space, and their constraints, such as counts, non-negativity and censoring.
**[D]** State the observation times, which state variables are observed, and the structure of the observation noise.

**Step 3: construct summary statistics.**
Choose functions of the data that isolate the consequences most relevant to the goals and most difficult to model.
**[D]** Take them from the dynamics, not from computational convenience:

- autocorrelation, spectra and periods for oscillation;
- growth rates and saturation for growth;
- occupancy, transitions and dwell times for regimes;
- correlation functions and cluster sizes for space;
- quantiles of trajectories in general.

Give each statistic thresholds from domain experts, which mark where a plausible value becomes one that causes concern; they are not sharp classifications.
An approximate, self-consistent set is enough, and it may be refined in later iterations.

## Phase II: with the model, before the data

*No observed data enters this phase.*

**Step 4: develop the model.**
Specify the dynamics, the observation model, and priors over all parameters, including noise scales, initial conditions and hyperparameters, as one forward simulation.
In the first iteration it need only be sophisticated enough to attempt an answer.

**Step 4a: verify simulator fidelity [D].**
Run the simulator on a grid or random sample of prior configurations, and look for NaNs, explosions, implausible trajectories and solver warnings.
Compare with a smaller step or tighter tolerance as well, because a wrong trajectory can look plausible.
Look hardest at stiff systems, near bifurcations, and at approximations such as tau-leaping.
Simulator bugs are the most common source of failure in this workflow, and they corrupt everything after them.

**Step 5: construct summary functions.**
Choose functions of the parameters for prior pushforward checks.
**[D]** Use derived quantities that show the behaviour a configuration implies: steady states, periods, bifurcation indicators, reproduction numbers, Lyapunov exponents.
**[A]** If a network will learn summaries, decide here which hand-made statistics stay beside it: people can judge only those, and Steps 7, 13 and 14 need them.

**Step 6: simulate the Bayesian ensemble.**
Draw parameters from the prior, solve, apply the observation model, and keep the pairs.
**[A]** The same ensemble trains the approximator, so its size and coverage limit the result.
A region with few simulations is calibrated badly there, and the diagnostics do not show the gap unless you look for it.
Fresh simulations during training reduce memorization, and cost time.
Record failed simulations and how many there were: dropping them silently changes the prior.

**Step 7: prior checks (Question 1).**
Compare the pushforwards of Steps 3 and 5 with the experts' thresholds.
**[D]** Look at the trajectories themselves, for example as quantile ribbons over time, and check that the prior does not put excessive mass on degenerate regimes such as immediate extinction, divergence or absorbing states.

**Step 8: configure the approximation.**
**[A]** Choose the summary network for the kind of data, the inference network, the adapter that turns simulator output into training input, and the training settings with the simulation budget.
If a service in another language is to run the trained approximator, confirm that it can be exported to that language before planning the service.
Test it on the chosen architecture, untrained: export the summary network, the inference network with its sampling procedure, and the adapter's transforms, run them in the serving language, and compare the results with the original.
Without amortization, choose the sampler and its tuning.

**Step 9: train, or fit the simulated ensemble.**
**[A]** Watch training and validation loss.
Without amortization, fit the posterior of each simulated dataset, and record diagnostics, SBC ranks, z-scores and contractions.

**Step 10: algorithmic calibration (Question 2).**
On simulated datasets that were not used in training, run simulation-based calibration (SBC), calibration ECDFs with simultaneous bands, and recovery plots.
**[A]** The gap between training and validation loss shows an approximator that memorizes; that is a different overfitting from the model's.
With MCMC, examine its own diagnostics across the ensemble as well.
**[D]** Check calibration separately near bifurcations and at the boundary between regimes, and trace each failure to the parameters and data that caused it.

**Step 11: inferential calibration (Question 3).**
Examine z-scores and contraction together, NRMSE, and any utility function, across the ensemble.
**[D]** Watch parameters that enter the dynamics redundantly or that the observations constrain weakly, for example two rates of which only the ratio shows.
**[A]** Sweep over observation designs (number of time points, observed variables, noise) to find the smallest experiment that suffices.

**Step 11a: validate the scope of amortization [A].**
Where the approximator covers a range of contexts, such as the number of observations, their times or experimental conditions, check calibration for each context separately.
It can be calibrated on average and wrong for one configuration.

## Phase III: with the data

**Step 12: fit the observation.**
Only now does the observed data enter the analysis.
Without amortization, fit it with the configuration of Step 8 that Step 10 calibrated.

**Step 13: diagnose this fit.**
**[A]** Step 10 vouches for the approximator only where the simulations were.
So test whether the observation lies inside their distribution:

- its learned summary, by Mahalanobis distance or a density estimate in summary space;
- its hand-made statistics, against the ensemble's;
- further simulations near the inferred posterior, to check the approximation there.

With MCMC, check the sampler's diagnostics on this fit.
**[D]** A regime that the prior avoids, such as oscillation under a prior that favours fixed points, gives an unreliable posterior, however good the global calibration.

**Step 14: posterior retrodictive checks (Question 4).**
Draw from the posterior, simulate again with all noise, and compare with the observation through the summary statistics.
**[D]** Overlay quantile ribbons on the observed series, and compare temporal, spectral and distributional summaries and regime occupancy.
A value in the tails is a question for domain expertise: a rare fluctuation, or a wrong model.
These checks show consistency with this one observation only; held-out observations test more.

**Step 15: celebrate.**
If all checks that matter to the goals pass, stop.
The model is adequate for this question in the tested domain, and new data, questions or precision can restart the cycle.

## What each failure means, and where to return

| Failure | Seen at | Return to |
|---|---|---|
| Prior pushforwards or predictions outside the thresholds | 7 | **4**: model assumptions, priors, dynamical structure |
| **[D]** NaNs, explosions, solver warnings | 4a | **4a**: smaller steps, an implicit solver for stiff systems, boundary cases. **4** if no reasonable solver can handle the dynamics |
| **[A]** Loss diverges or converges poorly; large gap to validation | 9 | **8**: architecture, learning rate, simulation budget, adapter. **4** if it persists: reparameterize, since the posterior geometry may be intrinsically difficult |
| SBC ranks not uniform, ECDF outside its bands, biased recovery | 10 | **8**: tune, or retrain with more simulations or a better architecture. **4**: reparameterize, or strengthen priors as far as domain expertise supports it. **1**: simplify the goals if inference is intractable |
| Poor z-scores, low contraction where it matters, high NRMSE | 11 | **8** first, if the approximator ignores the data (`06-data-contract-and-diagnostic-reference.md`, "Calibration on simulated datasets"). **4**: domain expertise, identifiability. **1**: redesign the experiment, or temper the goals |
| **[A]** Calibrated on average, wrong for one context | 11a | **8**: more simulations for that context, or a narrower scope that is stated |
| **[A]** Observation outside the training distribution | 13 | **4**: expand the prior to cover the regime. **8**: retrain with simulations that cover it |
| Retrodiction fails in a way that Step 1 anticipated | 14 | **4**: add the anticipated mechanism |
| Retrodiction fails in a surprising way | 14 | **1**: reconsider dynamics, noise and observation process with domain experts |

- **Carry only the qualitative failure forward, not the quantitative features of the data, to guard against overfitting.**
  A retrodictive check may trigger domain expertise; the expertise alone then decides how the model changes.
- **[D] Low contraction has two causes once the approximator is known to use the data.**
  A structural one lies in the model, such as only a ratio being identifiable: reparameterize or accept it.
  A practical one lies in the data: more observations or less noise would resolve it, so redesign the experiment.
- **Stronger priors may cure a computational problem only if the behaviour they suppress really conflicts with domain expertise.**
  Otherwise they are a bias.
- Less ambitious goals and a simpler model are a legitimate outcome.
- Document every version of the model and the approximator, and every analysis tried, so that others can detect overfitting.

## What a change invalidates [A]

| Changed | Simulations | Approximator |
|---|---|---|
| Prior, dynamics or observation model | Invalid | Invalid: retrain, or fine-tune on new simulations |
| Only the architecture (Step 8) | Can be reused | Retrain |
| Only more simulations from the same model | Extended | Can be fine-tuned |

After any change, the calibration of Steps 10 to 11a is repeated, because it belongs to the old approximator.
