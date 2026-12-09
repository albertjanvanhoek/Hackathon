---
name: epi-report
description: Assemble a run into a structured results file and render a short report (research question, key finding scoped to its estimand, estimates, figures, caveats, cleaning summary, formal verification, provenance and approvals) as Markdown and HTML. Stage 5 of epi-pipeline.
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
| `uncertain_observation` | observation drift detected (v0.9: `observation_drift` by the protocol's rule; by default onset-date completeness drift) | "Recorded cases with a known onset date changed … may reflect reporting" |
| `growing` | lower bound of r > 0 | "Recorded cases with a known onset date are increasing …" |
| `declining` | upper bound of r < 0 | "… are decreasing …" |
| `uncertain` | interval of r includes 0 | "The trend … is uncertain" |

"Recorded cases with a known onset date" is the default claim subject; with the v0.9 outcome
handling the headline names the protocol's subject instead (for example "Recorded cases by onset
date (missing onset dates imputed, recent days corrected for reporting delay)" or "Recorded cases by
report date"), and the uncertain_observation headline names the diagnostic that drifted.

The report must not be used to claim that "the outbreak is growing"; the headline is about
recorded cases as counted, and the interpretation line states the conditions under which it
describes the outbreak. When anything was imputed or nowcast, the report also gives the unadjusted
estimate for comparison.

## Inputs and outputs
See `contracts.yaml` → `report`. `results.json` holds aggregates only; `report.md` is
rendered from it, `report.html` from `report.md` (a failed conversion fails the stage).

## Method
1. Collect the research question (from `00_protocol/question.json`), aggregates, estimates,
   diagnostics, the Z3 results so far (`formal/*.json`), provenance and approvals into `results.json`.
2. Derive the verdict and headline by the rule above.
3. Render `report.md` from `results.json` only; no row-level object is available to the renderer.

## Assumptions
- None beyond those listed in the report's caveats (taken from `model_report.json`).

## Validator
- `verdict_recomputed`: verdict recomputed from `estimates.csv` and the drift rule for the spec's outcome handling (v0.9: onset completeness and/or delay drift; by default completeness only).
- `headline_matches_verdict`: the single key-finding line equals `results.json`, its wording and numbers fit the verdict, and it names the protocol's claim subject.
- `numbers_bound_to_estimates`: estimates table row by row; every "R = x" in the text is an R value.
- `caveats_present`: all model warnings and assumptions appear.
- `figures_resolve`: both figure links exist.
- `no_case_ids`: no case id with letters appears as a token (literal comparison; numeric-only ids cannot be checked and are counted in the detail).
- `question_stated`: the research question and every PECO description equal `00_protocol/question.json`.
- `hypothesis_assessed` (v0.8): the hypothesis outcome is recomputed from the interval, the region and the drift flag (supported, contradicted, inconclusive or not assessable), and the "Hypothesis versus observation" section states it with the observed numbers.
- `formal_summary_matches`: the formal-verification table has one row per formal set, recomputed from `formal/<set>.json`, all discharged.

## Formal obligations
`framework/formal/theory/report.smt2`, discharged by Z3 after the validator. The interval comes from
`03_model/estimates.csv`, the drift flag from `03_model/model_report.json`, the verdict from
`results.json` and the claims from `report.md` (literal phrases); stable ascertainment is left free:
- `facts_consistent`: vacuity guard.
- `verdict_entailed_by_evidence`: the reported verdict is the one the decision rule gives.
- `headline_makes_one_primary_claim`: exactly one primary claim in the key-finding line.
- `claims_licensed_by_verdict`: every claim in the report is licensed, whatever is assumed about ascertainment.
- `outbreak_claim_not_entailed`: witness — the evidence does not entail an outbreak-level claim.
- `hypothesis_outcome_entailed` (v0.8): the reported hypothesis outcome is the one `hyp_outcome_of` gives for the interval, region and drift flag.

## Failure probes
- `imputation_corrects_completeness_drift` (v0.9): flat incidence with rising onset completeness, onsets imputed: verdict uncertain, headline names the imputation.
- `report_date_basis_runs` (v0.9): a linelist without any onset date is analysed by report date end to end.
- `formal_report_outbreak_claim`: an outbreak-level sentence added to the report; Z3 must refuse it.
- `report_false_headline`: headline changed to the opposite direction; must fail.
- `report_extra_R`: an invented R value appended to the text; must fail.
- `report_numeric_case_id`: a numeric case id must not cause a false alarm.
- `report_regex_case_id`: a case id with regex characters must not crash the validator.
- `hypothesis_assessed_and_recorded`: a supported hypothesis is reported and appended to the ledger.
- `hypothesis_outcome_misreported`: the outcome changed in results.json; the validator must fail.
- `formal_hypothesis_outcome_misreported`: the same with the validator neutralised; Z3 must refuse it.
- `completeness_drift_headline`: constant incidence with rising onset completeness must not produce a growth headline.

## Decisions
- Agent may: present the headline, interpretation and caveats verbatim; answer questions from `results.json`.
- Human decides: whether the report is shared, and with whom; small-cell suppression rules
  for the intended audience (not implemented yet).

## Upgrade path
Quarto template with organisation branding, a decision-maker summary, translations,
small-cell suppression. Keep `results.json` as the single source for all text.
