---
name: epi-analyse
description: Turn a clean case table into daily and ISO-weekly incidence by onset date plus a descriptive summary (sex, age band, district) in R. Use as stage 2 of epi-pipeline or for descriptive epidemiology of a linelist.
---

# epi-analyse

**Run:** `Rscript skills/epi-analyse/scripts/run.R <spec.yaml> <run_dir>`
**Validate:** `Rscript skills/epi-analyse/scripts/validate.R <spec.yaml> <run_dir>`
**Reads** `01_clean/clean.csv`. **Writes** `02_analyse/incidence_daily.csv`,
`incidence_weekly.csv`, `summary.json`.

## What it does

- Daily counts by onset date, from first onset to the cutoff date, zeros filled.
- ISO weeks (Monday start, label `YYYY-Www`).
- Counts by sex, district and the age bands in `spec$reference$age_bands`;
  median age; cases without onset reported separately (not dropped silently).

## Checks that matter

Totals must reconcile: daily = weekly = cases with onset; cases with + without onset = all cases.

## Upgrade path

`incidence2` for grouped incidence (by district, age) and other intervals.
Add grouped outputs as new files; do not change the existing ones.
