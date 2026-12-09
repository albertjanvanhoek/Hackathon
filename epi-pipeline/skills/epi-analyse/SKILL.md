---
name: epi-analyse
description: Restrict a clean case table to the PECO population and turn it into daily and ISO-weekly incidence by onset date, a descriptive summary, and the share of cases with a known onset date per report week. Stage 2 of epi-pipeline.
stage: analyse
---

# epi-analyse

**Run:** `Rscript skills/epi-analyse/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Describe the recorded cases over time and by group, and measure one part of the
observation process: how complete onset dates are over time.

## Claims this output supports
Incidence counts are counts of **population cases (the P of the protocol) with a known onset
date**, by onset date: the PECO outcome.
They must not be used to claim true incidence: recent days are incomplete because of
reporting delay, and cases without an onset date are not in the series.
`completeness_weekly.csv` shows whether the share with an onset date changes by report week.

## Inputs and outputs
See `contracts.yaml` → `analyse`.

## Method
- Population: keep the cleaned records that satisfy `00_protocol/question.json` →
  `population.operational` (districts, sex, age range; unknown age excluded when an age range is set).
- Daily counts by onset date from first onset to the cutoff, zeros filled.
- ISO weeks (Monday start, label `YYYY-Www`).
- Counts by sex, district and the age bands in `reference$age_bands`.
- Completeness: per ISO week of report date, cases and cases with an onset date.

## Assumptions
- Report date is available for most cases (cases without one are left out of the
  completeness table; their number is in `summary.json`).

## Validator
Recomputes everything from `01_clean/clean.csv`, restricted to the population as written in the
**spec** (not `question.json`, so a protocol error is not reproduced):
- `population_recomputed`: cleaned records, records outside the population and population size.
- `daily_recomputed`: count per date, integer, contiguous.
- `ends_at_cutoff`: series ends at the cutoff date.
- `weekly_recomputed`: count per ISO week and week labels.
- `strata_recomputed`: totals and counts by sex and district.
- `completeness_recomputed`: per report week, cases and cases with onset date.

## Formal obligations
`framework/formal/theory/analyse.smt2`, discharged by Z3 after the validator. The formal population
predicate `in_population` (`theory/peco.smt2`) is applied by Z3 to every distinct record pattern of
`clean.csv`:
- `facts_consistent`: vacuity guard.
- `population_count_matches_predicate`: case counts in `summary.json` equal the predicate's count.
- `daily_outcome_matches_predicate`: every daily count equals the predicate-restricted number of records with that onset date.
- `daily_series_contiguous_to_cutoff`: one row per day from first onset to the cutoff.
- `weekly_is_sum_of_daily`: weekly rows are the ISO weeks of the series and each is the sum of its days.
- `completeness_matches_predicate`: per report week, counts equal the predicate's; proportions in [0,1] and equal k/n.

## Failure probes
- `analyse_population_ignored`: the stage ignores a population restriction; must fail.
- `formal_analyse_population_predicate`: consistent outputs for a population that differs from the PECO one; Z3 must refuse them.
- `analyse_reverse_daily`: reverses daily counts, keeping the total; must fail.
- `analyse_reverse_weekly`: reverses weekly counts, keeping labels; must fail.

## Decisions
- Agent may: nothing to decide; the stage is fully determined by the spec.
- Human decides: age bands and the population restriction (in the spec, locked at the protocol checkpoint).

## Upgrade path
`incidence2` for grouped incidence (by district, age). Add grouped outputs as new files.
