---
name: epi-protocol
description: Turn the spec's PECO research question into operational definitions, a rendered protocol and a resolved data dictionary, before any data is read, so that a human can lock the question at the protocol checkpoint. Stage 0 of epi-pipeline.
stage: protocol
---

# epi-protocol

**Run:** `Rscript skills/epi-protocol/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Fix what the analysis is about before looking at the data: the population, exposure,
comparator, outcome, time frame, effect measure, how the outcome is dated and how missing onset
dates and the most recent days are handled (v0.9), and how the verdict is decided. The result is a pre-registration bound by hash to everything after it.

## Claims this output supports
`question.json` is the operational research question of this run and `data_dictionary.*`
defines every variable the run will produce. They must not be used to claim that the data
meet these definitions (later stages and their Z3 obligations check that), nor that the
free-text descriptions are a faithful summary of the operational definitions: a human checks
that at the `protocol` checkpoint.

## Inputs and outputs
See `contracts.yaml` → `protocol`. Reads only `input/spec.yaml`, plus the framework's
`dictionary.yaml` and `contracts.yaml`. `question.json` is the machine-readable question;
`protocol.md` is rendered from it; `data_dictionary.csv` and `data_dictionary.json`
(Frictionless Table Schema) are the same dictionary in two forms.

## Method
1. Reject question types other than `growth_trend`.
2. Population: unique recorded cases notified by the cutoff; `districts`, `sex`, `age_years`
   resolved to explicit lists or ranges (`all` is kept as a flag and expanded for reading).
3. Exposure / comparator: onset day t+1 versus t (offsets 1 and 0) within the time frame.
4. Outcome: population cases per outcome day, by the spec's outcome handling (v0.9; defaults
   reproduce v0.8): `date_basis` onset (cases with a known, plausible onset date) or report (cases
   by report date); `missing_onset` exclude or impute (onset imputed from the report date, M series);
   `recent_days` trim or nowcast (offset for the share already reported). The protocol records the
   claim subject (what exactly is counted), the number of series and which drift diagnostics count.
5. Time frame: the spec's fit window, or for `auto` first onset to cutoff − truncation.
6. Effect measure: log incidence-rate ratio per day (r), with the derived quantities.
7. Missing outcome timing, recent days, the drift rule (`observation_drift_of`), decision rule,
   licensed and unlicensed claims (about the claim subject), assumptions (missing at random given
   report date and district when imputing): fixed text that mirrors `framework/formal/theory/core.smt2`.
8. Data dictionary: `dictionary.yaml` plus the raw columns of the spec mapping, domains
   resolved from the spec.

## Assumptions
- The free-text descriptions in the spec describe the operational definitions (not testable
  here; reviewed by a human at the checkpoint).

## Validator
Re-derives from the spec, `contracts.yaml` and `dictionary.yaml`:
- `question_matches_spec`: population lists, age range, time frame end, effect measure, contrast of one day.
- `peco_complete`: every PECO element has a description and an operational definition; time frame, effect measure, missing outcome timing, decision rule, assumptions and variables present.
- `dictionary_matches_contract`: exactly one entry per contract column and raw mapped column.
- `peco_variables_in_dictionary`: every variable referenced by the question is in the dictionary.
- `dictionary_csv_matches_json`: the CSV and the Table Schema JSON list the same variables and types.
- `protocol_renders_question`: `protocol.md` contains the question, every PECO description and every verdict.
- `outcome_handling_matches_spec` (v0.9): date basis, missing onsets, recent days, claim subject, number of series, drift sources and the outcome variable re-derived from the spec.
- `hypothesis_matches_spec` (v0.8): the hypothesis in question.json (id, version, statement, region, revision fields, empirical content) equals the spec's, and protocol.md states it under "Hypothesis (stated before the data)"; with no hypothesis, protocol.md says the analysis is descriptive.

## Formal obligations
`framework/formal/theory/protocol.smt2`, discharged by Z3 after the validator:
- `facts_consistent`: vacuity guard.
- `verdict_rule_partition`: theorem — exactly one verdict for every interval and drift flag.
- `verdict_licenses_one_primary_claim`: theorem — each verdict licenses exactly one primary claim.
- `outbreak_claim_requires_untestable_assumption`: theorem — outbreak claims need stable ascertainment.
- `outbreak_claim_not_entailed_by_data`: witness — 'growing' evidence leaves the outbreak claim unlicensed.
- `duration_positive_ordered`: theorem — log(2)/|r| at the bounds is positive and ordered.
- `R_same_side_of_one`: theorem — any increasing R(r) with R(0) = 1 is on the side of 1 given by the sign of r.
- `population_matches_spec`: question.json's population equals the spec's on the admissible domain.
- `exposure_comparator_contrast`: exposure and comparator one day apart.
- `time_frame_within_observation`: time frame as specified and inside the observation window.
- `dictionary_matches_contract`: dictionary entries = contract columns.
- `peco_variables_in_dictionary`: every PECO variable is defined.
- `dictionary_domains_match_spec`: categorical domains non-empty; district and sex domains equal the spec's.
- `hypothesis_supported_sound` (v0.8): theorem — if the outcome is supported, every value of the interval lies in the region.
- `hypothesis_contradicted_sound`: theorem — if the outcome is contradicted, no value of the interval lies in the region.
- `hypothesis_inconclusive_sound`: theorem — if the outcome is inconclusive, the interval has values both inside and outside the region.
- `hypothesis_well_formed`: the hypothesis region is well formed, within the plausible range of r and about the question's effect measure (vacuous without a hypothesis).
- `hypothesis_falsifiable`: witness — some plausible value of r would contradict the hypothesis.
- `outcome_handling_matches_spec` (v0.9): the outcome handling and number of series in question.json are the spec's.
- `drift_rule_covers_uncorrected_bias` (v0.9): the drift sources stated are those of `observation_drift_of` for this handling, and for the default handling the rule is exactly the v0.8 completeness rule.

Semantic checks (v0.3): `framework/semantic/check.py protocol`, after Z3. The question and the dictionary
become a knowledge graph in the epi ontology (`framework/semantic/ontology/epi.ttl`), closed under OWL 2 RL
and checked with the SHACL shapes in `framework/semantic/shapes/protocol.ttl`; results in `semantic/protocol.*`:
- `graph_consistent`: consistency guard — no node in two disjoint classes (e.g. two kinds of PECO element).
- `question_peco_complete`: exactly one population, exposure, comparator, outcome, effect measure, time frame.
- `peco_element_defined`: every PECO element has a description and an operational definition.
- `peco_bound_to_dictionary`: every PECO element is bound to at least one variable the dictionary defines.
- `effect_measure_specified`: one confidence level in (0, 1).
- `variable_defined`: name, description, value type, a role from the `epi:Roles` scheme, missing coding, one table.
- `categorical_has_code_list`: every categorical variable has a non-empty SKOS code list.
- `table_has_variables`: every dictionary table has variables.
- `hypothesis_stated` (v0.8): a hypothesis, if present, has a statement, a rationale, a region text and is about the effect measure (vacuous without one).

## Failure probes
- `protocol_population_mismatch`: question.json widened to all districts while the spec restricts them; must fail.
- `protocol_dictionary_missing_column`: a contract column removed from the dictionary; must fail.
- `spec_population_unknown_district`: a population district not in the reference list; the harness must reject the spec.
- `semantic_protocol_outcome_unbound`: the outcome bound to no variable (validator neutralised); the semantic step must fail.
- `semantic_protocol_variable_without_role`: a dictionary variable without a role (validator neutralised); the semantic step must fail.
- `formal_hypothesis_not_about_estimand`: the hypothesis moved to another estimand (validator neutralised); Z3 must refuse it.
- `protocol_outcome_handling_mismatch` (v0.9): question.json leaves out missing onsets while the spec imputes them (validator neutralised); Z3 must refuse it.
- `spec_report_basis_with_impute` (v0.9): counting by report date while imputing onsets; the harness must reject the spec.
- `hypothesis_unfalsifiable`, `revision_ignores_evidence`, `revision_still_contradicted`, `revision_unchanged_claim`, `ledger_tampered`: refused before the run by the learning obligations (`framework/formal/theory/learning.smt2`); `revision_admitted`: a valid revision is admitted and recorded.

## Decisions
- Agent may: draft the `question:` block in the spec (text, descriptions, restrictions) from the request.
  In the dashboard this is a conversation (`interview.md`, run by `dashboard/interview.R`): Claude, with no
  tools and no data, asks one thing at a time, keeps a protocol card and ends with a plain-language
  read-back. Only the human's confirmation of the read-back writes the `question:` and `hypothesis:` blocks.
- Human decides: the question itself, including the outcome handling (impute, nowcast, report date),
  at the `protocol` checkpoint, before any data is cleaned.

## Upgrade path
More question types (comparisons between groups or periods, with their own effect measures and
decision rules) as new `question.type` values, each with its own formal theory. Further outcome
handling: imputation conditioned on age and sex, time-varying delays. Keep
`question.json` and the dictionary formats.
