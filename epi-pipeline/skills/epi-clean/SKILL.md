---
name: epi-clean
description: Clean a raw outbreak linelist in R into a standard case table (dedupe, parse mixed date formats, standardise sex/age/district), with a complete ledger of every transformation and a short list of anomalies for human review. Stage 1 of epi-pipeline.
stage: clean
---

# epi-clean

**Run:** `Rscript skills/epi-clean/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Turn a messy linelist into one row per case with standard codes, without losing track of
what was changed and why.

## Claims this output supports
`clean.csv` is the spec's interpretation of the raw file: one row per unique normalised case
id, values mapped by the rules below. It must not be used to claim that the data are
correct: duplicates are detected by case id only, and values are standardised, not verified.
A missing onset date means "unknown or implausible", not "no symptoms". Values conform to the
domains of the data dictionary fixed at the protocol stage (`00_protocol/data_dictionary.*`); the
PECO population restriction is **not** applied here (that is `analyse`), so `clean.csv` holds
every unique case.

## Inputs and outputs
See `contracts.yaml` → `clean`. Reads the run's read-only raw snapshot via `spec$data$raw_path`.
`ledger.csv` holds every transformation (original value, new value, rule, source row);
`flags.csv` holds only anomalies that need a decision.

## Method
1. Map raw columns to standard names (`spec$data$columns`).
2. Normalise case ids (trim, upper case); rows without id are excluded.
3. Remove duplicates by normalised id, keep the first; flag duplicates with conflicting values.
4. Parse dates strictly with `spec$data$date_formats` in order (round-trip check); onset or
   report outside `[plausible_onset_min, cutoff_date]` becomes missing and is flagged.
5. Map sex codes (`reference$sex_codes`); unknown codes become `unknown` and are flagged.
6. Parse ages (`34`, `34y`, `34 years`); negative or above `age_max` becomes missing.
7. Match districts case-insensitively, then fuzzily within `district_max_edit_distance`
   when the nearest match is unique.

## Assumptions
- The case id identifies a case, not a sample or a visit (checked indirectly: many
  conflicting duplicates are flagged for review).
- The order of `date_formats` resolves ambiguous dates such as `03/04/2026` (not testable here).

## Validator
Recomputes from the raw snapshot, never from `cleaning_report.json`:
- `columns_match_contract`: column names and order.
- `raw_rows_reconciled`: raw rows (counted from the file) = clean + duplicates + rows without id, each removal in the ledger.
- `case_ids_match_raw`: clean ids are exactly the unique normalised raw ids.
- `onset_in_range`: all dates ISO and inside the plausible range; some case has a known outcome date (an onset date, or a report date when the question counts by report date, v0.9).
- `codes_standard`: sex, district and age within their domains.
- `ledger_covers_changes`: every value that differs from its raw string has a ledger entry with that result.

## Formal obligations
`framework/formal/theory/clean.smt2`, discharged by Z3 after the validator; counts come from the raw snapshot and the ledger, not from `cleaning_report.json`:
- `facts_consistent`: vacuity guard.
- `rows_reconciled`: raw rows = clean + duplicates + rows without id; ledger removals equal the counts from the raw file.
- `case_ids_unique`: every case id once.
- `categorical_values_in_domain`: every district and sex value in its dictionary domain.
- `age_in_domain`: ages numeric and within [0, age_max].
- `dates_in_domain`: onset and report dates ISO and within [plausible_onset_min, cutoff].

## Failure probes
- `formal_clean_domain_violation`: a district outside the reference list written to clean.csv with a matching ledger entry; Z3 must refuse it.
- `clean_drop_case`: deletes a case and adjusts the stage's own counts; must fail.
- `clean_silent_normalisation`: removes ledger entries; must fail.

## Decisions
- Agent may: adjust column mapping, date format order and reference lists in the spec.
- Human decides: whether flagged anomalies (conflicting duplicates, implausible dates,
  unknown districts) are acceptable, at the `clean` checkpoint.

## Upgrade path
`cleanepi` (Epiverse-TRACE) for richer date and dictionary handling; `linelist` for tagging
standard variables. Keep `clean.csv`, `ledger.csv` and `flags.csv` as they are.
