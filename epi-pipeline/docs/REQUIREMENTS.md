# Requirements (v0.6)

Generated from `requirements.yaml` by `Rscript framework/check_requirements.R --render`. Do not edit by hand.

## The request (26 Nov 2026)

> Within this pipeline I would like to work with a formal research question (PECO) which is as well defined as possible. And I would like to work with Z3 formalisation from start to finish. So please first think about an architecture to integrate Z3 formalisation, from start to finish, and then implement it. On top make the pipeline FAIR by design - this means that the output has an RO-Crate style output. Thus the dataset, the data dictionary, the research materials, the meta data, and on top the Z3 formalisation. Adapt everything that is required. (Formalise this full request so nothing will be forgotten.)

## The request (30 Nov 2026)

> Exactly - the combined idea would be a strength. At the moment I tried to implement a Z3-step (as an easier to use version compared to LEAN). Please inspect and try to include the other checks too - OWL/SHACL?

## The request (30 Nov 2026, later)

> So we will need to formalize the architecture we have - and work towards an experiment where we can switch - steps on and off - and see the impact on speed, quality, money, time (etc.) so someone can formally appreciate the benefit of different components. [...] As it becomes something we can test during the hackathon. And can publish afterwards.

## The request (1 Dec 2026)

> Could you add an interface to the workflow? Thus an overview what the agent are doing when the workflow runs?

## The request (5 Dec 2026)

> (After a proposal to add a proof-checked Bend 2 core for the deterministic decision logic, author-time mutations of that logic in R and in Bend, and a bend_core component in the architecture model:) Yes Please add this. And please start writing a research paper on the method testing we are gearing up for. (6 Dec 2026, after a methodological review of the paper, on the proposal to fix the paper (1), run the specification-adequacy and testing-comparator experiments (2) and draft the agent-study protocol (3):) PLease fix thepaper (1,2,3)

Traceability proved with Z3 (`framework/formal/theory/requirements.smt2`): every part of the request is covered; every requirement is implemented and verified.

## Formal research question (PECO)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| Q1 | The spec holds a structured research question with population, exposure, comparator, outcome, effect measure and confidence level, checked before the run starts. | `contracts.yaml`<br>`specs/example_outbreak.yaml`<br>`framework/lib.R` | `probe:spec_population_unknown_district`<br>`check:protocol/peco_complete`<br>`obligation:spec/population_within_reference` |
| Q2 | Every PECO element has three layers - plain text, an operational definition bound to data-dictionary variables, and an SMT-LIB predicate. | `skills/epi-protocol/scripts/run.R`<br>`framework/formal/theory/peco.smt2`<br>`framework/formal/theory/core.smt2` | `check:protocol/question_matches_spec`<br>`check:protocol/peco_variables_in_dictionary`<br>`obligation:protocol/population_matches_spec`<br>`obligation:protocol/peco_variables_in_dictionary` |
| Q3 | The question is as well defined as possible - population unit and restrictions, exposure/comparator contrast of one day, outcome measurement, time frame, effect measure with derived quantities, handling of missing outcome timing, fixed decision rule, licensed and unlicensed claims, assumptions. | `skills/epi-protocol/scripts/run.R`<br>`skills/epi-protocol/SKILL.md` | `check:protocol/peco_complete`<br>`obligation:protocol/exposure_comparator_contrast`<br>`obligation:protocol/time_frame_within_observation`<br>`obligation:spec/population_nonvacuous` |
| Q4 | The question is fixed before any data is processed - the protocol stage reads only the spec, and a human approves it at a hash-bound checkpoint. | `contracts.yaml`<br>`skills/epi-protocol/scripts/run.R`<br>`run_pipeline.R`<br>`framework/approve.R` | `probe:approval_requires_terminal`<br>`probe:resume_after_output_change`<br>`probe:formal_result_changed_at_checkpoint` |
| Q5 | The computation follows the question - the population restriction is applied, and Z3 proves that the counts equal the formal population predicate evaluated over the cleaned records. | `skills/epi-analyse/scripts/run.R`<br>`framework/formal/facts.R`<br>`framework/formal/theory/analyse.smt2` | `check:analyse/population_recomputed`<br>`obligation:analyse/population_count_matches_predicate`<br>`obligation:analyse/daily_outcome_matches_predicate`<br>`probe:analyse_population_ignored`<br>`probe:formal_analyse_population_predicate`<br>`probe:analyse_population_restricted` |
| Q6 | The report states the question and scopes the conclusion to the estimand; Z3 proves that the verdict follows from the evidence and that every claim is licensed. | `skills/epi-report/scripts/run.R`<br>`framework/formal/theory/report.smt2` | `check:report/question_stated`<br>`obligation:report/verdict_entailed_by_evidence`<br>`obligation:report/claims_licensed_by_verdict`<br>`probe:formal_report_outbreak_claim` |

## Z3 from start to finish

| id | requirement | implemented by | verified by |
|---|---|---|---|
| Z1 | An architecture document describes the Z3 integration from start to finish before the implementation. | `docs/ARCHITECTURE.md` | `script:docs/ARCHITECTURE.md` |
| Z2 | Every step - spec preflight, protocol, clean, analyse, model, visualise, report, package - has proof obligations in SMT-LIB 2.6 discharged by Z3. | `framework/formal/prove.R`<br>`framework/formal/theory/spec.smt2`<br>`framework/formal/theory/protocol.smt2`<br>`framework/formal/theory/clean.smt2`<br>`framework/formal/theory/analyse.smt2`<br>`framework/formal/theory/model.smt2`<br>`framework/formal/theory/visualise.smt2`<br>`framework/formal/theory/report.smt2`<br>`framework/formal/theory/package.smt2` | `script:framework/lint_skills.R`<br>`probe:formal_spec_age_bands`<br>`probe:formal_clean_domain_violation`<br>`probe:formal_model_window_shifted`<br>`probe:formal_visualise_incomplete_week`<br>`probe:formal_package_tampered` |
| Z3 | The harness enforces the obligations - a stage passes only with a fresh result in which every required obligation got its expected answer; unknown or timeout is failure. | `run_pipeline.R`<br>`framework/lib.R`<br>`contracts.yaml` | `probe:formal_unknown_fails`<br>`probe:formal_stale_result` |
| Z4 | A vacuity guard (facts_consistent, expected sat) opens every obligation set. | `framework/formal/theory/spec.smt2`<br>`framework/lib.R`<br>`framework/lint_skills.R` | `probe:formal_vacuity_guard`<br>`obligation:clean/facts_consistent` |
| Z5 | Facts are extracted independently by protected framework code from upstream artifacts, not from a stage's account of itself. | `framework/formal/facts.R` | `probe:formal_analyse_population_predicate`<br>`obligation:clean/rows_reconciled` |
| Z6 | Data-free theorems cover the decision rule, claim licensing, durations and R. | `framework/formal/theory/protocol.smt2`<br>`framework/formal/theory/core.smt2` | `obligation:protocol/verdict_rule_partition`<br>`obligation:protocol/verdict_licenses_one_primary_claim`<br>`obligation:protocol/outbreak_claim_requires_untestable_assumption`<br>`obligation:protocol/duration_positive_ordered`<br>`obligation:protocol/R_same_side_of_one` |
| Z7 | Every instance file is self-contained and re-runnable with plain z3; the solver version is recorded. | `framework/formal/prove.R`<br>`framework/formal/smt.R` | `probe:package_verify_script` |
| Z8 | Formal results are bound into integrity checks and approvals. | `run_pipeline.R`<br>`framework/approve.R`<br>`framework/lib.R` | `probe:formal_result_changed_at_checkpoint` |

## FAIR by design (RO-Crate)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| F1 | Every completed run ends in an RO-Crate 1.2 (06_package/crate) following the Process Run Crate conventions. | `skills/fair-package/scripts/run.R`<br>`contracts.yaml` | `check:package/metadata_is_rocrate_1_2`<br>`obligation:package/required_metadata_present` |
| F2 | The crate contains the dataset (raw snapshot if allowed, cleaned and derived tables). | `skills/fair-package/scripts/run.R` | `check:package/contents_complete`<br>`obligation:package/required_contents_present` |
| F3 | The crate contains a data dictionary covering every column of every table, human and machine readable (CSV and Frictionless Table Schema), linked from each table entity. | `dictionary.yaml`<br>`skills/epi-protocol/scripts/run.R`<br>`skills/fair-package/scripts/run.R` | `check:package/dictionary_covers_tables`<br>`obligation:package/tables_fully_described`<br>`obligation:protocol/dictionary_matches_contract`<br>`probe:protocol_dictionary_missing_column` |
| F4 | The crate contains the research materials - protocol, spec, contracts, dictionary schema, harness, framework code and skills. | `skills/fair-package/scripts/run.R` | `check:package/contents_complete`<br>`obligation:package/required_contents_present` |
| F5 | The crate carries metadata - name, description, date, licence, creators, keywords, research question; every file with type, size and sha256. | `skills/fair-package/scripts/run.R`<br>`specs/example_outbreak.yaml` | `check:package/checksums_recomputed`<br>`obligation:package/checksums_match`<br>`obligation:package/every_file_described`<br>`probe:package_tampered_file`<br>`probe:package_undescribed_file` |
| F6 | Provenance - one action per stage, validator and formal set, and per human approval. | `skills/fair-package/scripts/run.R` | `check:package/provenance_complete`<br>`obligation:package/provenance_covers_stages` |
| F7 | The crate carries the Z3 formalisation - theory, instances, solver output, results and a verification script. | `skills/fair-package/scripts/run.R` | `check:package/formal_results_copied`<br>`obligation:package/upstream_formal_passed`<br>`probe:package_verify_script` |
| F8 | Access to row-level data is explicit in the spec - include, or reference_only with checksum-described withheld entities. | `contracts.yaml`<br>`skills/fair-package/scripts/run.R`<br>`framework/formal/theory/package.smt2` | `check:package/row_level_policy`<br>`obligation:package/row_level_policy_respected`<br>`probe:package_row_level_leak`<br>`probe:package_reference_only_withholds` |
| F9 | Packaging is a stage like the others - contract, independent validator, Z3 obligations - with a human-readable preview. | `skills/fair-package/SKILL.md`<br>`skills/fair-package/scripts/validate.R`<br>`framework/formal/theory/package.smt2` | `script:framework/lint_skills.R`<br>`check:package/files_match_metadata` |

## Adapt everything

| id | requirement | implemented by | verified by |
|---|---|---|---|
| A1 | Every framework part is adapted - contracts, harness, lib, approve, lint, skill standard and template, all stage skills and the orchestrator, tool policy, guardrails, evaluation specs, probes, CI and documentation. | `contracts.yaml`<br>`run_pipeline.R`<br>`framework/lib.R`<br>`framework/approve.R`<br>`framework/lint_skills.R`<br>`framework/SKILL_STANDARD.md`<br>`framework/skill_template/SKILL.md`<br>`framework/TOOL_POLICY.md`<br>`framework/guardrails/protect_paths.py`<br>`framework/guardrails/claude-code-settings.example.json`<br>`skills/epi-pipeline/SKILL.md`<br>`evals/simulate.R`<br>`../.github/workflows/epi-pipeline.yml`<br>`README.md` | `script:framework/lint_skills.R`<br>`script:tests/run_adversarial.R` |
| A2 | The v0.1 guarantees still hold - all earlier probes and evaluation criteria pass. | `tests/adversarial/probes.R`<br>`evals/score.R` | `script:evals/score.R`<br>`probe:clean_drop_case`<br>`probe:completeness_drift_headline`<br>`probe:hook_blocks_known_bypasses` |
| A3 | Honest limits - what Z3 does not verify and what was not tested here are documented. | `README.md`<br>`docs/ARCHITECTURE.md` | `script:README.md` |

## Formalise the request

| id | requirement | implemented by | verified by |
|---|---|---|---|
| R1 | The request is formalised as numbered requirements with implementation and verification, and coverage is proved mechanically with Z3. | `requirements.yaml`<br>`framework/check_requirements.R`<br>`framework/formal/theory/requirements.smt2`<br>`docs/REQUIREMENTS.md` | `obligation:requirements/every_request_part_covered`<br>`obligation:requirements/every_requirement_implemented`<br>`obligation:requirements/every_requirement_verified`<br>`probe:requirements_trace_detects_gap` |

## Semantic layer: OWL + SHACL (v0.3)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| S1 | An OWL 2 RL ontology defines the PECO question, the data dictionary (variables, tables, roles as SKOS) and the provenance, reusing schema.org, PROV-O and SKOS instead of new terms; it reads RO-Crate actions as PROV-O activities and classifies them by instrument. | `framework/semantic/ontology/epi.ttl` | `semantic:protocol/graph_consistent`<br>`semantic:package/provenance_covers_stages`<br>`probe:semantic_package_action_two_kinds` |
| S2 | The knowledge graph of a run is built by the protected framework from upstream sources (question, dictionary, crate metadata, contracts), never by a stage, and its IRIs are the crate's, so description and definition of a thing are one node. | `framework/semantic/kg.py`<br>`framework/semantic/context/ro-crate-1.2-subset.jsonld` | `semantic:package/table_columns_defined`<br>`semantic:package/dictionary_tables_published`<br>`probe:semantic_package_undefined_column` |
| S3 | Before any data are processed, SHACL shapes check that the locked question is complete and every PECO element is bound to a defined variable, and that every variable has a type, a role from the role scheme and, if categorical, a code list. | `framework/semantic/shapes/protocol.ttl`<br>`contracts.yaml`<br>`run_pipeline.R` | `semantic:protocol/question_peco_complete`<br>`semantic:protocol/peco_bound_to_dictionary`<br>`semantic:protocol/variable_defined`<br>`semantic:protocol/categorical_has_code_list`<br>`probe:semantic_protocol_outcome_unbound`<br>`probe:semantic_protocol_variable_without_role` |
| S4 | On the published crate, SHACL shapes check FAIR metadata, file integrity, that every stage output was validated and verified, and that the results trace back (transitively) to the spec, the raw data and the question. | `framework/semantic/shapes/package.ttl`<br>`skills/fair-package/scripts/run.R` | `semantic:package/root_dataset_fair`<br>`semantic:package/stage_outputs_verified`<br>`semantic:package/lineage_reaches_inputs`<br>`probe:semantic_package_lineage_broken`<br>`probe:semantic_package_validation_missing` |
| S5 | No semantic check holds vacuously - an inconsistent OWL closure fails, and a shape without focus nodes fails unless annotated with the reason. | `framework/semantic/check.py` | `semantic:package/graph_consistent`<br>`probe:semantic_vacuous_shape_fails`<br>`probe:semantic_package_action_two_kinds` |
| S6 | Semantic results are bound like Z3 results (nonce, integrity, checkpoint and approval hashes), and Z3 in turn proves that the crate carries the passed semantic results - the two layers check each other. | `framework/lib.R`<br>`run_pipeline.R`<br>`framework/formal/theory/package.smt2`<br>`framework/formal/facts.R` | `probe:semantic_result_changed_at_checkpoint`<br>`obligation:package/upstream_semantic_passed`<br>`probe:formal_package_semantic_result_failed` |
| S7 | The crate ships the ontology, the shapes, the knowledge graphs, the SHACL reports and a script that reproduces them, and describes the semantic checks in its provenance. | `skills/fair-package/scripts/run.R` | `probe:semantic_verify_script`<br>`obligation:package/required_contents_present`<br>`semantic:package/stage_outputs_verified` |
| S8 | Contracts, lint, skills, CI and documentation cover the semantic layer, including its limits. | `contracts.yaml`<br>`framework/lint_skills.R`<br>`skills/epi-protocol/SKILL.md`<br>`skills/fair-package/SKILL.md`<br>`../.github/workflows/epi-pipeline.yml`<br>`docs/ARCHITECTURE.md`<br>`README.md` | `script:framework/lint_skills.R`<br>`script:docs/ARCHITECTURE.md` |

## Architecture model and ablation experiment (v0.4)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| E1 | The architecture is formalised as data - every component with where it acts, what it reads and checks, which requirements it guarantees, whether it can be switched off and which components audit it - and Z3 proves the model is well formed and agrees with the harness. | `architecture.yaml`<br>`framework/check_architecture.R`<br>`framework/formal/theory/architecture.smt2`<br>`docs/ARCHITECTURE_MODEL.md` | `obligation:architecture/toggles_match_harness`<br>`obligation:architecture/active_components_guarantee_requirements`<br>`obligation:architecture/audits_only_switchable`<br>`probe:architecture_detects_mismatch`<br>`script:framework/check_architecture.R` |
| E2 | Components can be switched off one by one, only in evaluation runs; a real analysis always runs every component, and the configuration is recorded in the manifest. | `run_pipeline.R`<br>`framework/lib.R` | `probe:disable_refused_for_real_analysis`<br>`probe:disabled_guard_declared` |
| E3 | A disabled guard is declared, never silently missing - the report, the crate, the package validator, Z3 and the SHACL shapes check against the recorded configuration, and the crate states which components ran. | `skills/fair-package/scripts/run.R`<br>`skills/fair-package/scripts/validate.R`<br>`skills/epi-report/scripts/run.R`<br>`framework/formal/theory/package.smt2`<br>`framework/formal/facts.R`<br>`framework/semantic/kg.py`<br>`framework/semantic/shapes/package.ttl` | `semantic:package/configuration_declared`<br>`semantic:package/stage_outputs_verified`<br>`obligation:package/upstream_semantic_passed`<br>`probe:semantic_configuration_misdeclared`<br>`probe:disabled_guard_declared` |
| E4 | A classified fault corpus (structure, data, computation, claim, question, metadata, provenance, tampering), each fault traced to the probe it comes from and marked whether it can change the published conclusion. | `experiments/ablation/faults.yaml` | `script:experiments/ablation/run_ablation.R` |
| E5 | An ablation runner switches components on and off (leave-one-out, single, full, factorial designs) and measures detection, the catching component, late detection, silent harm to the published conclusion, false alarms and time per run and per component. | `experiments/ablation/run_ablation.R`<br>`experiments/ablation/report_ablation.R` | `script:experiments/ablation/run_ablation.R`<br>`script:experiments/ablation/results/v0.4-full/report.md` |
| E6 | The experiment is pre-registered as a PECO question with expectations and limits stated before the first full run, so its results can be published. | `experiments/ablation/PROTOCOL.md` | `script:experiments/ablation/PROTOCOL.md` |
| E7 | Planned components (Lean certification, SPARQL competency questions, ODRL policies) are in the model but inert until implemented, so the experiment measures them once they exist. | `architecture.yaml` | `obligation:architecture/planned_components_inert` |

## Interface: live run dashboard (v0.5)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| V1 | Every run has a live, self-contained dashboard (no network) that shows the locked question, which stage and which check is running, the result of every gate per stage (stage script, contract, validator, Z3, OWL/SHACL, integrity), switched-off components, and on failure the reason, the unproved obligations or failing shapes, and the end of the stage log. | `framework/dashboard.R`<br>`framework/dashboard_template.html`<br>`run_pipeline.R` | `probe:dashboard_rendered`<br>`probe:dashboard_shows_failure` |
| V2 | What the agent does is shown next to what the pipeline does - every tool call the guardrail hook sees is recorded (tool, target, allowed or blocked, never file contents) and appears in the run's activity, and outputs/index.html lists every run and recent agent activity. | `framework/guardrails/protect_paths.py`<br>`framework/guardrails/claude-code-settings.example.json`<br>`framework/dashboard.R` | `probe:hook_records_activity`<br>`probe:dashboard_rendered` |
| V3 | The dashboard only observes - it decides nothing, a rendering error never stops a run, and it can be switched off (EPI_DASHBOARD=0) so it does not enter the ablation timings. | `run_pipeline.R`<br>`experiments/ablation/run_ablation.R` | `probe:dashboard_never_breaks_run` |

## Authoring: proof-checked core and author-time faults (v0.6)

| id | requirement | implemented by | verified by |
|---|---|---|---|
| B1 | The decision rule, claim licensing, the ISO week start and the age-range rule of the population exist as one Bend 2 core whose laws restate the corresponding Z3 theorems and rules, and every law is proven (`bend PROOF.bend` prints ALL PROOFS CHECK). | `framework/bend/core.bend`<br>`framework/bend/LAWS.bend`<br>`framework/bend/PROOF.bend` | `script:experiments/authoring/run_authoring.R` |
| B2 | An author-time fault corpus, written before the experiment, mutates the same logic in the R stage scripts and in the Bend core and states for each mutation whether it breaks a law (with a counterexample) or is equivalent. | `experiments/authoring/mutations.yaml` | `script:experiments/authoring/run_authoring.R` |
| B3 | The experiment runs every mutation through the Bend proof checker (PROOF.bend unchanged) and through the pipeline on every evaluation case with every guard on, and reports acceptance, the guard that stopped each run, and undetected changes of the published conclusion. | `experiments/authoring/run_authoring.R`<br>`experiments/authoring/README.md` | `script:experiments/authoring/run_authoring.R` |
| B4 | The Bend core is a component of the architecture model that acts when stage logic is written or edited, outside the run-time stage gate, so the run-time ablation is unchanged. | `architecture.yaml` | `obligation:architecture/active_components_guarantee_requirements`<br>`obligation:architecture/active_components_implemented`<br>`obligation:architecture/toggles_match_harness` |
| B5 | Strengthened laws (LAWS_v2.bend, v0.7) are stated with predicates written independently of the core (spec.bend), hold on the operational domain of valid intervals, tie every claim to its verdict for both values of the ascertainment flag, state age membership for every range, and include witnesses that every verdict occurs; PROOF_v2.bend proves them. | `framework/bend/spec.bend`<br>`framework/bend/LAWS_v2.bend`<br>`framework/bend/PROOF_v2.bend` | `script:experiments/specification/run_checks.R` |
| B6 | A specification-adequacy and testing-comparator experiment runs task-invalid and valid alternative implementations, with the author-time mutations, through both law sets (proofs and a bounded exhaustive check), targeted unit tests and seeded random property tests, and reports task-correctness, compliance and proof acceptance separately. | `experiments/specification/variants.yaml`<br>`experiments/specification/props.bend`<br>`experiments/specification/TESTS.bend`<br>`experiments/specification/run_checks.R`<br>`experiments/specification/README.md` | `script:experiments/specification/run_checks.R` |

