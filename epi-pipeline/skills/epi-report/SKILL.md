---
name: epi-report
description: Assemble a run into a structured results file and render a short report (key finding scoped to its estimand, estimates, figures, caveats, cleaning summary, provenance and approvals) as Markdown and HTML. Stage 5 of epi-pipeline.
stage: report
---

# epi-report

**Run:** `Rscript skills/epi-report/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Give decision makers one page that says what was estimated, what it shows, how sure we are
and what it rests on.

## Claims this output supports
Exactly the verdict in `results.json`, derived by rule:

| verdict | rule | headline starts with |
|---|---|---|
| `uncertain_observation` | onset-date completeness drift detected | "Recorded cases with a known onset date changed … may reflect reporting" |
| `growing` | lower bound of r > 0 | "Recorded cases with a known onset date are increasing …" |
| `declining` | upper bound of r < 0 | "… are decreasing …" |
| `uncertain` | interval of r includes 0 | "The trend … is uncertain" |

The report must not be used to claim that "the outbreak is growing"; the headline is about
recorded onset-dated cases, and the interpretation line states the conditions under which it
describes the outbreak.

## Inputs and outputs
See `contracts.yaml` → `report`. `results.json` holds aggregates only; `report.md` is
rendered from it, `report.html` from `report.md` (a failed conversion fails the stage).

## Method
1. Collect aggregates, estimates, diagnostics, provenance and approvals into `results.json`.
2. Derive the verdict and headline by the rule above.
3. Render `report.md` from `results.json` only; no row-level object is available to the renderer.

## Assumptions
- None beyond those listed in the report's caveats (taken from `model_report.json`).

## Validator
- `verdict_recomputed`: verdict recomputed from `estimates.csv` and the completeness diagnostic.
- `headline_matches_verdict`: the single key-finding line equals `results.json` and its wording and numbers fit the verdict.
- `numbers_bound_to_estimates`: estimates table row by row; every "R = x" in the text is an R value.
- `caveats_present`: all model warnings and assumptions appear.
- `figures_resolve`: both figure links exist.
- `no_case_ids`: no case id with letters appears as a token (literal comparison; numeric-only ids cannot be checked and are counted in the detail).

## Failure probes
- `report_false_headline`: headline changed to the opposite direction; must fail.
- `report_extra_R`: an invented R value appended to the text; must fail.
- `report_numeric_case_id`: a numeric case id must not cause a false alarm.
- `report_regex_case_id`: a case id with regex characters must not crash the validator.
- `completeness_drift_headline`: constant incidence with rising onset completeness must not produce a growth headline.

## Decisions
- Agent may: present the headline, interpretation and caveats verbatim; answer questions from `results.json`.
- Human decides: whether the report is shared, and with whom; small-cell suppression rules
  for the intended audience (not implemented yet).

## Upgrade path
Quarto template with organisation branding, a decision-maker summary, translations,
small-cell suppression. Keep `results.json` as the single source for all text.
