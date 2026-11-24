---
name: epi-model
description: Estimate epidemic growth rate, doubling or halving time and the reproduction number R from daily incidence in R (log-linear quasi-Poisson fit, Wallinga-Lipsitch with a gamma generation interval). Use as stage 3 of epi-pipeline or when asked how fast an outbreak grows.
---

# epi-model

**Run:** `Rscript skills/epi-model/scripts/run.R <spec.yaml> <run_dir>`
**Validate:** `Rscript skills/epi-model/scripts/validate.R <spec.yaml> <run_dir>`
**Reads** `02_analyse/incidence_daily.csv`. **Writes** `03_model/estimates.csv`,
`model_fit.csv`, `model_report.json`.

## Method (v0)

- Fit window: first onset to `cutoff - right_truncation_days` (or `spec$model$fit_window`).
- `glm(cases ~ t, family = quasipoisson)`: growth rate r with Wald 95% CI that
  accounts for overdispersion.
- Doubling time `log(2)/r` (halving time if r < 0); infinite bound when the CI crosses 0.
- R = (1 + r·θ)^k for a gamma generation interval with shape k and scale θ from the spec.

## Warnings the agent must pass on

`model_report.json$warnings`: short window, few cases, strong overdispersion, or a
growth rate that differs strongly between the two halves of the window (trend change:
a single exponential is then the wrong model — say so, and consider a shorter window).

## Judgement calls

- The generation interval is an assumption; it must come from literature for this
  pathogen and be stated in the spec.
- `right_truncation_days` should exceed most of the onset-to-report delay.

## Upgrade path

`EpiEstim` for time-varying R(t); `EpiNow2` for R(t) with delay distributions and
nowcasting. Add `R_t.csv` as a new output; keep `estimates.csv`.
