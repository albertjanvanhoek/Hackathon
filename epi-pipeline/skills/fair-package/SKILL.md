---
name: fair-package
description: Package a completed run as an RO-Crate 1.2 (Process Run Crate conventions) with the dataset, data dictionary, research materials, provenance metadata and the Z3 formalisation, so the run is findable, accessible, interoperable and reusable. Last stage of epi-pipeline.
stage: package
---

# fair-package

**Run:** `Rscript skills/fair-package/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
Make every run FAIR by design: one self-describing folder that can be deposited (Zenodo,
WorkflowHub, an institutional repository) and understood, checked and reused without the
person who ran it.

## Claims this output supports
`06_package/crate/` contains, byte-identical, the files of this run that the spec allows to
share, and `ro-crate-metadata.json` describes each of them (type, size, sha256, variables),
the research question, the software, and one action per stage, validator, formal set and
approval. It must not be used to claim that the analysis is correct (the stages, validators
and Z3 obligations are the evidence for that, and they are inside), nor that withheld
row-level files are available.

## Inputs and outputs
See `contracts.yaml` → `package`. Reads the whole run folder and the framework code.
Writes `crate/` (with `ro-crate-metadata.json`, `ro-crate-preview.html`, `README.md`) and
`package_report.json`.

## Method
1. Mirror the run folder into `crate/` (same relative paths): spec, manifest, log, stage
   records, checkpoints, approvals, stage outputs with their `validation.json`, formal
   results of `spec` … `report`, console logs under `logs/`.
2. Row-level files (`input/raw.csv`, `01_clean/clean.csv`, `ledger.csv`, `flags.csv`) only
   if `fair.row_level_data: include`; otherwise a `#withheld/<path>` entity with size,
   sha256 and conditions of access.
3. Research materials under `materials/` (harness, contracts, dictionary schema, framework
   code, all skills); the Z3 theory under `formal/theory/`; `formal/verify.sh`.
4. Metadata: RO-Crate 1.2 descriptor; root `Dataset` (title, description, date, licence,
   creators, keywords, profile `https://w3id.org/ro/wfrun/process/0.5`, `about` the research
   question); a `File` per file with `encodingFormat`, `contentSize`, `sha256`, and for tables
   `variableMeasured` pointing to one `PropertyValue` per dictionary variable; the PECO
   elements; `SoftwareApplication`s for skills, harness and Z3; `CreateAction`s per stage,
   validator and formal set; `ReviewAction`s per approval.
5. `ro-crate-preview.html` (with the JSON-LD embedded) and `README.md`.

## Assumptions
- The licence and creators in `fair:` are correct and the creators agree to be named (not testable here).
- The four row-level files are the only files with case-level data (stated in
  `framework/formal/theory/package.smt2` as policy; not testable beyond that list).

## Validator
Independent of `run.R`; recomputes from the crate and the run folder:
- `metadata_is_rocrate_1_2`: context and descriptor are RO-Crate 1.2; ids unique; every local reference resolves.
- `files_match_metadata`: the `File` entities are exactly the files in the crate (except metadata and preview).
- `checksums_recomputed`: sha256 and size of every file recomputed.
- `dictionary_covers_tables`: every column of every CSV is a `variableMeasured` and a dictionary entry.
- `contents_complete`: every shareable stage output, formal result and provenance file of the run is in the crate, byte-identical.
- `row_level_policy`: row-level files present iff the spec says `include`; otherwise withheld entities with the right checksum.
- `provenance_complete`: run, validate and formal actions for every stage; a review action for every approval.
- `formal_results_copied`: the formal results in the crate equal the run's, and all passed.

## Formal obligations
`framework/formal/theory/package.smt2`, discharged by Z3 after the validator; the result stays in the run folder (`formal/package.*`):
- `facts_consistent`: vacuity guard.
- `required_contents_present`: dataset, dictionary, protocol, materials, metadata, formalisation and report files present.
- `every_file_described`: files and data entities coincide.
- `checksums_match`: recorded sha256 and size equal the files'.
- `tables_fully_described`: every table column has a dictionary entry; every table lists its variables.
- `required_metadata_present`: RO-Crate 1.2, Process Run Crate profile, name, description, date, licence, creator, keywords, research question.
- `upstream_formal_passed`: formal sets spec … report are included and passed.
- `upstream_semantic_passed`: the semantic set `protocol` is included (knowledge graph, SHACL report, result) and passed.
- `row_level_policy_respected`: row-level files included iff allowed, otherwise withheld entities.
- `provenance_covers_stages`: a complete CreateAction for every stage.

Semantic checks (v0.3): `framework/semantic/check.py package`, after Z3, on the published crate read as RDF
(local RO-Crate 1.2 context), merged with the knowledge graph of the crate's `00_protocol/` and the
instrument typing from `contracts.yaml`, closed under OWL 2 RL (`epi.ttl` reads the crate as PROV-O and
classifies every action by its instrument). Shapes: `shapes/protocol.ttl` and `shapes/package.ttl`;
results in `semantic/package.*` (run folder). The protocol-level checks `graph_consistent`,
`question_peco_complete`, `peco_element_defined`, `peco_bound_to_dictionary`, `effect_measure_specified`,
`variable_defined`, `categorical_has_code_list`, `table_has_variables` and `hypothesis_stated` are repeated on the published
copy, plus:
- `root_dataset_fair`: name, description, ISO date, licence IRI, named creators (ORCID recommended: warning), keywords, profile, research question.
- `data_entity_integrity`: every file has a well-formed sha256, a byte size, a media type and a description.
- `table_columns_defined`: every column in a table's variableMeasured is defined in the dictionary.
- `dictionary_tables_published`: every dictionary variable of a published table is in its variableMeasured.
- `peco_variables_published`: every PECO variable is in a published table or a described withheld one.
- `provenance_covers_stages`: every stage before `package` has a complete stage run (classified by OWL).
- `stage_outputs_verified`: every stage output was taken by a validation and a Z3 verification (and a semantic check where required).
- `lineage_reaches_inputs`: every report output depends (transitive `epi:dependsOn`) on the spec, the raw linelist and question.json.
- `checkpoints_approved`: outputs of checkpoint stages of an analysis run have a human review (vacuous in evaluation runs, by annotation).
- `configuration_declared` (v0.4): the crate declares for every guard component whether it ran, equal to the recorded configuration (`manifest.json`).

Configuration (v0.4): in an evaluation run with components disabled (`--disable=`), the crate writes provenance
actions only for the components that ran, ships `formal/` only if Z3 ran and `semantic/` only if the semantic
layer ran, and declares the configuration (`#configuration`, `#component/<toggle>`). The validator, Z3
(`validator_enabled`, `semantic_enabled`) and the shapes (`stage_outputs_verified`) check against that record.

## Failure probes
- `package_tampered_file`: a crate file changed after its checksum was recorded; must fail.
- `package_undescribed_file`: an extra file in the crate without an entity; must fail.
- `package_row_level_leak`: row-level data copied while the spec says `reference_only`; must fail.
- `semantic_package_undefined_column`: a table measures an undefined column (validator neutralised); the semantic step must fail.
- `semantic_package_lineage_broken`: the provenance no longer reaches the spec (validator neutralised); the semantic step must fail.
- `semantic_package_validation_missing`: a stage's validation dropped from the provenance; the semantic step must fail.
- `semantic_package_action_two_kinds`: an action that is both a stage run and a Z3 verification; OWL inconsistency must fail the step.
- `semantic_vacuous_shape_fails`: a shape with no focus nodes fails.
- `semantic_verify_script`: `semantic/verify.sh` in the crate reproduces the semantic results.
- `formal_package_semantic_result_failed`: Z3 rejects a crate whose shipped semantic result did not pass.
- `disabled_guard_declared`: an evaluation run with Z3 and validators off completes and the crate declares exactly that.
- `semantic_configuration_misdeclared`: a crate claiming a disabled validator ran is rejected by `configuration_declared`.

## Decisions
- Agent may: fill in `fair:` (title, description, keywords) from the request; propose a licence.
- Human decides: the licence, the creators, whether row-level data may be included, and
  whether and where the crate is published.

## Upgrade path
Validate with an external RO-Crate validator in CI; add FAIR Signposting and a DOI on deposit;
ship a zipped crate; Workflow Run Crate (the pipeline as a `ComputationalWorkflow`). Keep the
crate layout (mirrors the run folder).
