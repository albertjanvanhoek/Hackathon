---
name: epi-analyse
description: Turn a clean case table into daily and ISO-weekly incidence by onset date, a descriptive summary, and the share of cases with a known onset date per report week. Stage 2 of epi-pipeline.
stage: analyse
---

# epi-analyse

**Run:** `Rscript skills/epi-analyse/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Describe the recorded cases over time and by group, and measure one part of the
observation process: how complete onset dates are over time.

## Claims this output supports
Incidence counts are counts of **recorded cases with a known onset date**, by onset date.
They must not be used to claim true incidence: recent days are incomplete because of
reporting delay, and cases without an onset date are not in the series.
`completeness_weekly.csv` shows whether the share with an onset date changes by report week.

## Inputs and outputs
See `contracts.yaml` → `analyse`.

## Method
- Daily counts by onset date from first onset to the cutoff, zeros filled.
- ISO weeks (Monday start, label `YYYY-Www`).
- Counts by sex, district and the age bands in `reference$age_bands`.
- Completeness: per ISO week of report date, cases and cases with an onset date.

## Assumptions
- Report date is available for most cases (cases without one are left out of the
  completeness table; their number is in `summary.json`).

## Validator
Recomputes everything from `01_clean/clean.csv`:
- `daily_recomputed`: count per date, integer, contiguous.
- `ends_at_cutoff`: series ends at the cutoff date.
- `weekly_recomputed`: count per ISO week and week labels.
- `strata_recomputed`: totals and counts by sex and district.
- `completeness_recomputed`: per report week, cases and cases with onset date.

## Failure probes
- `analyse_reverse_daily`: reverses daily counts, keeping the total; must fail.
- `analyse_reverse_weekly`: reverses weekly counts, keeping labels; must fail.

## Decisions
- Agent may: nothing to decide; the stage is fully determined by the spec.
- Human decides: age bands (in the spec).

## Upgrade path
`incidence2` for grouped incidence (by district, age). Add grouped outputs as new files.
