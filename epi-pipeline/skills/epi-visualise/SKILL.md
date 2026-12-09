---
name: epi-visualise
description: Draw a weekly epicurve (incomplete recent weeks marked) and a growth-fit plot in R with ggplot2, each from a data file written first so the plotted numbers can be checked. Stage 4 of epi-pipeline.
stage: visualise
---

# epi-visualise

**Run:** `Rscript skills/epi-visualise/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Show the time course and the model fit in two standard figures. (v0.9) Axis titles name the
outcome date (onset or report); when the protocol imputes or nowcasts, the growth figure also shows
the adjusted daily counts that the fit describes.

## Claims this output supports
The epicurve shows the PECO outcome: population cases **with a known onset date** per ISO week; weeks affected by
reporting delay are marked as incomplete. It must not be used to claim that the last weeks
show a decline, nor that cases without an onset date follow the same curve.

## Inputs and outputs
See `contracts.yaml` → `visualise`. `epicurve_data.csv` is the exact data drawn in `epicurve.png`.

## Method
- Epicurve: bars per ISO week of onset, lighter colour for weeks that overlap the truncated
  period; title states n with onset date, subtitle pathogen and data cutoff.
- Growth plot: daily counts (filled = in fit, open = excluded), fitted curve and interval,
  estimates in the subtitle taken from `estimates.csv`.

## Assumptions
- None beyond those of the upstream stages.

## Validator
- `png_valid`: both files are PNGs (signature and header) of at least 600×300 pixels.
- `plotted_data_recomputed`: `epicurve_data.csv` equals the weekly incidence with the expected
  incomplete-week status; growth plot data equal the daily incidence.
- `all_cases_plotted`: every figure plots all cases with an onset date.

## Formal obligations
`framework/formal/theory/visualise.smt2`, discharged by Z3 after the validator:
- `facts_consistent`: vacuity guard.
- `epicurve_equals_weekly`: the plotted weeks are the weekly incidence weeks, with the same counts.
- `epicurve_total_equals_outcome`: the total drawn equals the outcome total.
- `incomplete_weeks_marked`: exactly the weeks overlapping the truncated period are marked incomplete.

## Failure probes
- `formal_visualise_incomplete_week`: the last week relabelled complete (validator neutralised); Z3 must refuse it.
- `visualise_garbage_png`: replaces the figures with text files; must fail.

## Decisions
- Agent may: nothing; the figures are fully determined.
- Human decides: figure conventions for the organisation (via a change to this skill).

## Upgrade path
Stratified epicurves (district, age band), maps. Register new figures in `figures.json`
with their own data file.
