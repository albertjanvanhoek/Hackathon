---
name: epi-clean
description: Clean a raw outbreak linelist in R into a standard case table (dedupe, parse mixed date formats, standardise sex/age/district) with row-level flags of every change. Use as stage 1 of epi-pipeline or whenever a linelist needs cleaning.
---

# epi-clean

**Run:** `Rscript skills/epi-clean/scripts/run.R <spec.yaml> <run_dir>`
**Validate:** `Rscript skills/epi-clean/scripts/validate.R <spec.yaml> <run_dir>`
**Reads** `spec$data$raw_path` (read-only). **Writes** `01_clean/clean.csv`, `flags.csv`,
`cleaning_report.json` (see `CONTRACTS.md`).

## What it does (in this order)

1. Maps raw column names to standard names via `spec$data$columns`.
2. Normalises case ids (trim, upper case); rows without id are excluded and flagged.
3. Removes duplicates by case id, keeps the first; flags *conflicting* duplicates
   (same id, different values) separately — those need a human look.
4. Parses dates with the formats in `spec$data$date_formats`, strictly (round-trip check);
   onset outside `[plausible_onset_min, cutoff_date]` is set to missing and flagged.
   Report before onset is flagged but kept.
5. Maps sex codes via `spec$reference$sex_codes`; unknown codes → `unknown`.
6. Parses ages like `34`, `34y`, `34 years`; negative or > `age_max` → missing.
7. Matches districts to `spec$reference$districts`, case-insensitive, then fuzzy within
   `district_max_edit_distance` if the nearest match is unique.

Every change is a row in `flags.csv`. Silent corrections are a bug.

## Judgement calls for the agent

- Ambiguous date formats (`03/04/2026`): the spec order decides. If the source country
  uses month-first, change the order in the spec, not the code.
- Many conflicting duplicates usually mean the id is not unique per case (e.g. per
  sample). Stop and ask.

## Upgrade path

`cleanepi` (Epiverse-TRACE) for richer date and dictionary handling; `linelist` for
tagging and validating standard variables. Keep the output contract.
