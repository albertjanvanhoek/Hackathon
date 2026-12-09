---
name: epi-analyse
description: Restrict a clean case table to the PECO population and turn it into daily and ISO-weekly incidence by onset (or report) date, a descriptive summary, the share of cases with a known onset date by report week, district, sex and age, and an aggregated report x onset x district table. Stage 2 of epi-pipeline.
stage: analyse
---

# epi-analyse

**Run:** `Rscript skills/epi-analyse/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Describe the recorded cases over time and by group, and measure one part of the
observation process: how complete onset dates are over time.

## Claims this output supports
Incidence counts are counts of **population cases (the P of the protocol) with a known onset
date**, by onset date — or, when the question counts by report date (v0.9), by report date: the
PECO outcome before any imputation or nowcast (those happen in `epi-model`).
They must not be used to claim true incidence: recent days are incomplete because of
reporting delay, and cases without an onset date are not in the series.
`completeness_weekly.csv` shows whether the share with an onset date changes by report week;
`missingness.csv` whether it depends on district, sex, age band or report week (a p-value tests
dependence; it does not show that onsets are missing at random, which no table can).
`report_onset_counts.csv` holds every population case once, aggregated by report date, onset date
and district.

## Inputs and outputs
See `contracts.yaml` → `analyse`.

## Method
- Population: keep the cleaned records that satisfy `00_protocol/question.json` →
  `population.operational` (districts, sex, age range; unknown age excluded when an age range is set).
- Daily counts by outcome date (onset, or report when `date_basis: report`) from the first such date to the cutoff, zeros filled.
- ISO weeks (Monday start, label `YYYY-Www`).
- Counts by sex, district and the age bands in `reference$age_bands`.
- Completeness: per ISO week of report date, cases and cases with an onset date.
- Missingness (v0.9): per level of district, sex, age band (`unknown` for missing age) and report
  week (`unknown` without report date), cases and cases with an onset date, with a likelihood-ratio
  test of a logistic regression per variable (empty when not testable).
- Report x onset x district counts (v0.9), aggregated, so no row-level table leaves this stage.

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
- `report_onset_recomputed` (v0.9): every (report date, onset date, district) count equals clean.csv; the total is the population.
- `missingness_recomputed` (v0.9): counts per level and the likelihood-ratio p-value per variable, recomputed without glm (closed-form binomial log-likelihoods).

## Formal obligations
`framework/formal/theory/analyse.smt2`, discharged by Z3 after the validator. The formal population
predicate `in_population` (`theory/peco.smt2`) is applied by Z3 to every distinct record pattern of
`clean.csv`:
- `facts_consistent`: vacuity guard.
- `population_count_matches_predicate`: case counts in `summary.json` equal the predicate's count.
- `daily_outcome_matches_predicate`: every daily count equals the predicate-restricted number of records with that outcome date (onset, or report with `date_basis: report`).
- `daily_series_contiguous_to_cutoff`: one row per day from first onset to the cutoff.
- `weekly_is_sum_of_daily`: weekly rows are the ISO weeks of the series and each is the sum of its days.
- `completeness_matches_predicate`: per report week, counts equal the predicate's; proportions in [0,1] and equal k/n.
- `report_onset_matches_predicate` (v0.9): the report x onset table's total, its counts per onset day and per report week, and its cases reported without onset equal the predicate's; no empty row.
- `missingness_counts_match_predicate` (v0.9): every district and sex level of the population has a row with the predicate's counts.

## Failure probes
- `analyse_population_ignored`: the stage ignores a population restriction; must fail.
- `formal_analyse_population_predicate`: consistent outputs for a population that differs from the PECO one; Z3 must refuse them.
- `analyse_reverse_daily`: reverses daily counts, keeping the total; must fail.
- `analyse_reverse_weekly`: reverses weekly counts, keeping labels; must fail.
- `analyse_report_onset_dropped` (v0.9): cases without onset date dropped from the report x onset table; must fail.
- `formal_analyse_report_onset_dropped` (v0.9): the same with the validator neutralised; Z3 must refuse it.

## Decisions
- Agent may: nothing to decide; the stage is fully determined by the spec.
- Human decides: age bands and the population restriction (in the spec, locked at the protocol checkpoint).

## Upgrade path
`incidence2` for grouped incidence (by district, age). Add grouped outputs as new files.
