---
name: epi-model
description: Estimate the growth rate of recorded onset-dated cases, doubling or halving time, and R (Wallinga-Lipsitch, gamma generation interval) from daily incidence in R, with a diagnostic for changing onset-date completeness. Stage 3 of epi-pipeline.
stage: model
---

# epi-model

**Run:** `Rscript skills/epi-model/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Quantify how fast recorded cases change, and check whether that change could be an artefact
of how onset dates are recorded.

## Claims this output supports
Estimand: **the growth rate of recorded cases with a known onset date, by onset date, within
the fit window** — the PECO effect measure (log incidence-rate ratio per day) for the population
and time frame fixed in `00_protocol/question.json`. It must not be used to claim epidemic growth or a reproduction number
unless case ascertainment and onset-date completeness were stable over the window.
`model_report.json$completeness_trend` tests the second; the first is not testable with
these data and is stated as an assumption. R additionally depends on the generation
interval from the spec.

## Inputs and outputs
See `contracts.yaml` → `model`. Core functions live in `scripts/model_core.R`, shared with
`evals/calibration.R` so calibration tests the code that runs.

## Method
1. Fit window: first onset to `cutoff − right_truncation_days` (or `model.fit_window`).
2. `glm(cases ~ t, family = quasipoisson)`: r with a Wald 95% interval.
3. Doubling time (r > 0) or halving time (r < 0) = log(2)/|r|, with interval bounds from the
   matching growth bounds; when the growth interval includes zero the unbounded side is
   infinite. Never negative.
4. R = (1 + r·θ)^k for a gamma generation interval (shape k, scale θ).
5. Completeness trend: binomial regression of the share with onset date on report week
   within the window; drift if p < 0.05 and the change ≥ `model.completeness_drift_threshold`.
6. Only `loglinear_quasipoisson` is implemented; any other `model.method` stops the stage.

## Assumptions
- Constant exponential growth in the window (checked: first vs second half warning).
- Stable onset-date completeness (checked: `completeness_trend`).
- Stable case ascertainment (not testable here).
- Generation interval from the spec (not testable here; source must be stated in the spec).

## Validator
Does not reuse `model_core.R`:
- `parameters_unique`: exactly growth_rate, one of doubling/halving time, R.
- `growth_rate_refit`: independent glm refit on `incidence_daily.csv` reproduces r and its interval.
- `R_recomputed`: R and its bounds from r and the spec's generation interval.
- `duration_recomputed`: durations positive, ordered, equal to log(2)/|r| at the matching bounds.
- `fit_matches_incidence`: observed counts in `model_fit.csv` equal the incidence.
- `window_excludes_truncation`: window ends before the truncated days.

## Formal obligations
`framework/formal/theory/model.smt2`, discharged by Z3 after the validator (which does the statistical refit):
- `facts_consistent`: vacuity guard.
- `estimate_table_well_formed`: exactly one growth rate, one duration and one R.
- `intervals_ordered`: lower <= estimate <= upper for r and R.
- `duration_matches_sign`: doubling time for r > 0, halving time for r < 0.
- `duration_consistent_with_r`: every duration bound equals log(2)/|r| at the matching growth bound, or is infinite exactly when that bound has the wrong sign.
- `duration_positive_ordered`: finite durations positive and ordered.
- `R_side_of_one`: R and its bounds on the side of 1 given by the sign of r and its bounds.
- `window_within_observation`: fit window inside [first onset, cutoff − truncation].
- `window_as_specified`: fit window equals the spec's (the protocol time frame).

## Failure probes
- `formal_model_window_shifted`: the reported fit window differs from the one specified; Z3 must refuse it.
- `model_fabricated_R`: replaces R and the doubling time with invented values; must fail.
- `model_halving_crosses_zero`: near-stationary data; the halving-time interval must be non-negative.
- `spec_invalid_method`: unsupported `model.method`; the harness must reject the spec.
- `spec_negative_gi_sd`: negative generation-interval SD; the harness must reject the spec.

## Decisions
- Agent may: report the trend-change warning and suggest a different time frame. The fit window
  is the PECO time frame, locked at the `protocol` checkpoint: changing it means a new spec, a new
  run and a new protocol approval, never an edit to this run.
- Human decides: generation interval and its source; whether to accept the model at the
  `model` checkpoint, in particular when `completeness_trend.drift` is true.

## Upgrade path
`EpiEstim` for time-varying R(t); `EpiNow2` for delays and nowcasting; a completeness model
instead of dropping cases without onset. Add outputs such as `R_t.csv`; keep `estimates.csv`.
