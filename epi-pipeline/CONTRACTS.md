# Stage contracts

Every stage is called the same way, from the `epi-pipeline/` folder:

```
Rscript skills/<stage>/scripts/run.R      <spec.yaml> <run_dir>
Rscript skills/<stage>/scripts/validate.R <spec.yaml> <run_dir>
```

A stage reads only the files listed under *Reads* and writes only into its own
folder inside `<run_dir>`. As long as these contracts hold, a stage can be
rewritten or replaced (base R, cleanepi, EpiEstim, EpiNow2, ...) without
touching the others. Changing a contract is a team decision and must be
recorded here.

Each validator writes `<stage_dir>/validation.json`
(`{stage, passed, checks: [{name, passed, detail}]}`) and exits with status 1 on failure.

## 1. clean → `01_clean/`

Reads: `spec$data$raw_path` (never modified)

| File | Content |
|---|---|
| `clean.csv` | `case_id, date_onset, date_report, sex, age_years, district` — one row per unique case; dates ISO `YYYY-MM-DD` or empty; `sex` in `m/f/unknown`; `district` in `reference$districts` or `unknown` |
| `flags.csv` | `row, case_id, field, issue, raw_value, action` — every change or doubt, at row level |
| `cleaning_report.json` | counts: `n_raw, n_duplicates_removed, n_excluded, n_clean`, per-issue counts, date formats seen |

## 2. analyse → `02_analyse/`

Reads: `01_clean/clean.csv`

| File | Content |
|---|---|
| `incidence_daily.csv` | `date, cases` — contiguous dates from first onset to cutoff, zeros filled |
| `incidence_weekly.csv` | `week_start, iso_week, cases` — ISO weeks starting Monday |
| `summary.json` | `n_cases, n_with_onset, n_missing_onset`, counts by sex, district, age band; first/last onset |

## 3. model → `03_model/`

Reads: `02_analyse/incidence_daily.csv`

| File | Content |
|---|---|
| `estimates.csv` | `parameter, estimate, lower, upper, unit, method` — rows `growth_rate`, `doubling_time` (or `halving_time`), `R` |
| `model_fit.csv` | `date, observed, fitted, lower, upper, in_window` |
| `model_report.json` | fit window, n days, n cases in window, dispersion, warnings |

## 4. visualise → `04_visualise/`

Reads: `02_analyse/*`, `03_model/*`

| File | Content |
|---|---|
| `epicurve.png` | weekly epicurve by onset |
| `growth_fit.png` | daily counts with fitted curve, fit window and truncated days marked |
| `figures.json` | per figure: file, title, data source, total plotted |

## 5. report → `05_report/`

Reads: everything in `<run_dir>`

| File | Content |
|---|---|
| `report.md` (+ `report.html` if pandoc is present) | aggregate results only, provenance, validation summary, limitations. No row-level data. |
