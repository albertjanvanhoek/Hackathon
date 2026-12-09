---
name: epi-model
description: Estimate the growth rate of recorded cases (known onset date; or onsets imputed from report date and recent days nowcast; or by report date), doubling or halving time, and R (Wallinga-Lipsitch, gamma generation interval) in R, pooling imputations with Rubin's rules, with diagnostics for changing onset completeness and reporting delay. Stage 3 of epi-pipeline.
stage: model
---

# epi-model

**Run:** `Rscript skills/epi-model/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Quantify how fast recorded cases change, and check whether that change could be an artefact
of how onset dates are recorded.

## Claims this output supports
Estimand: **the growth rate of the protocol's claim subject within the fit window** — by default
recorded cases with a known onset date, by onset date; with the v0.9 outcome handling, recorded
cases by onset date with missing onsets imputed and/or recent days corrected for reporting delay,
or recorded cases by report date — the PECO effect measure (log incidence-rate ratio per day) for
the population and time frame fixed in `00_protocol/question.json`. It must not be used to claim
epidemic growth or a reproduction number unless case ascertainment and the observation process
were stable over the window. `model_report.json` tests what these data can show
(`completeness_trend`, `delay_trend`); `observation_drift` is the flag the verdict uses, by the
protocol's rule. Stable ascertainment and, when imputing, onsets missing at random given report
date and district are not testable and are stated as assumptions. R additionally depends on the
generation interval from the spec. `sensitivity` gives the unadjusted estimate for comparison.

## Inputs and outputs
See `contracts.yaml` → `model`. Core functions live in `scripts/model_core.R` and (v0.9)
`scripts/adjust_core.R`, shared with `evals/calibration.R` and `evals/calibration_adjusted.R` so
calibration tests the code that runs. `imputations.csv` holds every series the model was fitted to
(one when nothing is imputed or nowcast); `delay_distribution.csv` the truncation-corrected
cumulative delay distribution; `model_fit.csv` the observed, the adjusted (mean imputed count
divided by the share already reported) and the fitted counts.

## Method
1. Fit window: first onset to `cutoff − right_truncation_days` (or `model.fit_window`).
2. `glm(cases ~ t, family = quasipoisson)`: r with a Wald 95% interval — on each of M series
   (v0.9), with offset log F when nowcasting, pooled with Rubin's rules (t interval, Barnard-Rubin
   degrees of freedom); M = 1 reproduces the plain fit exactly.
   - Imputation: for a case reported on day r in district d without onset date, a delay is drawn from
     cases with both dates reported within +-`donor_window_days` in d (all districts below
     `min_donors`; the window doubles when needed); onset = r - delay. Each series uses an
     approximate Bayesian bootstrap of the donors.
   - Nowcast: F(k), the share reported within k days of onset, by the reverse-time (chain-ladder)
     estimator over cases with both dates, corrected for right truncation; delays above
     `max_delay_days` count as the maximum. The expected fraction of day t is F(cutoff - t).
3. Doubling time (r > 0) or halving time (r < 0) = log(2)/|r|, with interval bounds from the
   matching growth bounds; when the growth interval includes zero the unbounded side is
   infinite. Never negative.
4. R = (1 + r·θ)^k for a gamma generation interval (shape k, scale θ).
5. Completeness trend: binomial regression of the share with onset date on report week
   within the window; drift if p < 0.05 and the change ≥ `model.completeness_drift_threshold`.
   Delay trend (v0.9): log-linear quasi-Poisson regression of the delay on onset day, cases with
   onset at least `max_delay_days` before the cutoff; drift if p < 0.05 and the mean changes by at
   least `delay_drift_days`. `observation_drift` = `observation_drift_of` (core.smt2): completeness
   counts when cases without onset are left out of an onset count; the delay counts for imputation,
   nowcast and report-date counts.
6. Only `loglinear_quasipoisson` is implemented; any other `model.method` stops the stage.

## Assumptions
- Constant exponential growth in the window (checked: first vs second half warning).
- Stable onset-date completeness (checked: `completeness_trend`) when cases without onset are left out.
- Stable delay from onset to report (checked: `delay_trend`) when imputing, nowcasting or counting by report date.
- Onset dates missing at random given report date and district, when imputing (not testable;
  `02_analyse/missingness.csv` shows dependence on observed variables; a warning names sex or age).
- Few delays above `max_delay_days` when nowcasting (warned above 5%).
- Stable case ascertainment (not testable here).
- Generation interval from the spec (not testable here; source must be stated in the spec).

## Validator
Does not reuse `model_core.R` or `adjust_core.R`:
- `parameters_unique`: exactly growth_rate, one of doubling/halving time, R.
- `growth_rate_refit`: independent glm refit of every series in `imputations.csv` (with its offset), pooled with Rubin's rules written here, reproduces r and its interval; the number of series is the protocol's.
- `R_recomputed`: R and its bounds from r and the spec's generation interval.
- `duration_recomputed`: durations positive, ordered, equal to log(2)/|r| at the matching bounds.
- `fit_matches_incidence`: observed counts in `model_fit.csv` equal the incidence; adjusted counts equal the mean of the series divided by their expected fractions (equal to observed when nothing is adjusted).
- `window_excludes_truncation`: window ends before the truncated days.
- `imputation_consistent` (v0.9): every series holds the incidence's known cases plus non-negative imputed ones; per series, imputed onsets add up to the cases reported without onset (from `report_onset_counts.csv`) and never come after their report date (cumulative check).
- `nowcast_fraction_recomputed` (v0.9): `delay_distribution.csv` equals an independent reverse-time estimate; expected fractions in (0, 1], 1 beyond the maximum delay, non-increasing towards the cutoff, and on average within 0.15 of the full-data estimate (all 1 without nowcast).
- `observation_drift_recomputed` (v0.9): completeness and delay trends recomputed; the drift flag follows the protocol's rule for this outcome handling.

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
- `adjustment_as_protocol` (v0.9): the model used the spec's outcome handling and fitted exactly M series, numbered 1..M.
- `imputation_conserves_cases` (v0.9): per day the series hold M times the upstream known count (nothing imputed without imputation) and exactly one row per series; per series, imputed onsets in and before the series equal the cases reported without onset date. Checked on the series grouped by day and imputation; per-row identities are the validator's.
- `nowcast_fraction_valid` (v0.9): every expected fraction in (0, 1]; 1 without nowcast and at least the maximum delay before the cutoff; the mean over the series does not increase towards the cutoff.
- `observation_drift_by_rule` (v0.9): the drift flag is `observation_drift_of` applied to the protocol's handling and the two diagnostics.

## Failure probes
- `formal_model_window_shifted`: the reported fit window differs from the one specified; Z3 must refuse it.
- `model_fabricated_R`: replaces R and the doubling time with invented values; must fail.
- `model_halving_crosses_zero`: near-stationary data; the halving-time interval must be non-negative.
- `spec_invalid_method`: unsupported `model.method`; the harness must reject the spec.
- `spec_negative_gi_sd`: negative generation-interval SD; the harness must reject the spec.
- `model_imputation_drops_cases` (v0.9): one imputed series loses its imputed cases; must fail.
- `formal_model_imputation_not_conserved` (v0.9): the same with the validator neutralised; Z3 must refuse it.
- `model_nowcast_fabricated` (v0.9): the expected fractions of the last ten days halved; must fail.
- `formal_model_drift_rule_ignored` (v0.9): a drift flag that does not follow the rule (validator neutralised); Z3 must refuse it.

## Decisions
- Agent may: report the trend-change warning and suggest a different time frame. The fit window
  is the PECO time frame, locked at the `protocol` checkpoint: changing it means a new spec, a new
  run and a new protocol approval, never an edit to this run.
- Human decides: generation interval and its source; whether to accept the model at the
  `model` checkpoint, in particular when `completeness_trend.drift` is true.

## Upgrade path
`EpiEstim` for time-varying R(t); a joint model of delay and growth (`EpiNow2`-style) and
time-varying delays; imputation conditioned on age and sex. Add outputs such as `R_t.csv`; keep
`estimates.csv`.
