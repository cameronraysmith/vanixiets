# Data contract and diagnostic reference

## Diagnostics

Use the diagnostics that belong to the method.
Chain diagnostics say nothing about a trained network, and diagnostics of a trained network say nothing about a sampler.

### Chains: MCMC and HMC

- R-hat at most 1.01
- Effective sample size of at least 100 for each chain, in the bulk and in the tails
- No divergences (HMC)
- E-BFMI above 0.3 (HMC)

Variational inference has no chains, so these do not apply to it; it is judged by the next group.

### Calibration on simulated datasets: any method

These need posteriors fitted to a simulated ensemble.
A trained approximator gives them at almost no cost; with a sampler, they apply wherever Step 9 has fitted the ensemble.

- **SBC ranks**, tested with the log-gamma statistic, which is more sensitive than looking at the plot.
  It compares the ranks with a simulated null distribution; in BayesFlow's `calibration_log_gamma`, a value below 0 rejects uniform ranks at the 5% level.
  With many parameters, some fall below 0 by chance.
- **Calibration ECDFs with simultaneous confidence bands** show the kind of error: posteriors too narrow, too wide or biased.
- **Recovery**: posterior mean against true value.
- **Z-score and contraction, read together**:

  $$z = \frac{\mathbb{E}_{\text{post}}[f] - f(\theta^{\dagger})}{\operatorname{sd}_{\text{post}}[f]}, \qquad c = 1 - \frac{\operatorname{var}_{\text{post}}[f]}{\operatorname{var}_{\text{prior}}[f]}$$

  Low contraction means that the posterior learned little from the data: the data do not identify the parameter, or the approximator does not use them.
  High contraction with large z-scores means overconfidence: overfitting, or a faulty computation.
- **NRMSE** of the posterior means, as one number for accuracy.

**SBC of the parameters alone cannot see a posterior that equals the prior**: an approximator that ignores the data passes.
So read it together with contraction, or add test quantities that depend on the data (Modrák et al., *Simulation-Based Calibration Checking for Bayesian Computation: The Choice of Test Quantities Shapes Sensitivity*).
SBC also says nothing about data from outside the model's prior predictive distribution.

### Trained networks only

- **Misspecification**: the maximum mean discrepancy (MMD) between observed and simulated data in the learned summary space (Schmitt et al., *Detecting Model Misspecification in Amortized Bayesian Inference with Neural Networks*).
- **An ensemble of networks**, trained with controlled overlap of the data: where they disagree, the approximation itself is uncertain, which is not the posterior's uncertainty about the parameters.

### Independent of the method

- Prior predictive checks (Step 7) and posterior retrodictive checks (Step 14), which always simulate again.
- Whether the observation lies where inference was validated (Step 13): with a sampler, divergences and poor mixing hint at it; with a network, the distance in summary space.
- **Model comparison**: PSIS-LOO where pointwise likelihoods can be evaluated; for simulators, a network trained to map data to the probabilities of the models.
  A classifier two-sample test (C2ST) compares two sets of samples, so it tests an approximation and does not rank models.

## Data contract

The tables follow `preferences-data-modeling`: one Arrow schema for each table, versioned tables in Lance, Arrow record batches in memory, DataFusion for queries, and Polars or DataFusion from Python.
Parquet files and DuckDB are documented alternatives, for a project that already uses them.
One runtime owns each table and commits every write to it; the others read it or hand Arrow data over, through the C Data Interface within a process and as Arrow IPC between processes.

| Table | Step | Layout |
|---|---|---|
| Simulation ensemble | 6 | One row per pair of parameters and data; list and struct columns for trajectories of varying length and irregular grids |
| Diagnostics | 10 to 14 | One row per `(dataset_id, parameter)`: SBC rank, z-score, contraction. NRMSE and calibration metrics are computed over the ensemble: one row per parameter, in a table of their own |
| Posterior samples | 12 | `sample_id` and one column per parameter |
| Design sweeps | 11 | `design_config`, `parameter`, `metric_value` |
| Registry | all | `model_version`, `ensemble_path`, `approximator_path`, `timestamp`, `invalidated_by` |

- **The registry makes the rules in `SKILL.md`, "What a change invalidates", queryable.**
  Check it before reusing an ensemble or an approximator.
- An ensemble that a later training run may reuse is kept; delete one only when the registry marks it invalid and no result that is still in use rests on it.
- Pass query results on as a stream of record batches and do not collect them, so that memory stays bounded.

### From Arrow to the training framework

This boundary is the adapter of Step 8.
Do the transforms (types, logarithms of positive quantities, normalization) while the data is still in Arrow, in the query engine or in Rust.
Hand over whole numeric columns without nulls, one contiguous chunk per batch.
With nulls, several chunks, a misaligned buffer or 64-bit values that JAX narrows, the hand-over fails or copies; `preferences-python-development` has the details, in `03-arrow-zero-copy-boundary.md`.
Store the adapter's settings, such as means and scales, with the approximator, since inference must apply the same ones.

### Results in ArviZ's vocabulary

Name the groups of results as ArviZ's schema does, whatever the storage: `posterior`, `prior`, `prior_predictive`, `posterior_predictive`, `observed_data`, `log_likelihood`, `sample_stats`.
Losses of a trained network go into `sample_stats`.
Plots follow ArviZ's conventions as well.

The coupling is conceptual: versioned Arrow tables take the place of ArviZ's netCDF or Zarr files.
Where ArviZ computes or plots, convert the groups it needs at that point (in Python a [`DataTree` has replaced `InferenceData`](https://python.arviz.org/en/latest/user_guide/migration_guide.html)), and use netCDF or Zarr to exchange results with others.

### Serving results

See `preferences-hypermedia-development` section 08 for the choice of engine and the serving architecture.
Running the approximator itself in a service of another language is settled in Step 8, before training.
