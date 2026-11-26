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
- `row_level_policy_respected`: row-level files included iff allowed, otherwise withheld entities.
- `provenance_covers_stages`: a complete CreateAction for every stage.

## Failure probes
- `package_tampered_file`: a crate file changed after its checksum was recorded; must fail.
- `package_undescribed_file`: an extra file in the crate without an entity; must fail.
- `package_row_level_leak`: row-level data copied while the spec says `reference_only`; must fail.

## Decisions
- Agent may: fill in `fair:` (title, description, keywords) from the request; propose a licence.
- Human decides: the licence, the creators, whether row-level data may be included, and
  whether and where the crate is published.

## Upgrade path
Validate with an external RO-Crate validator in CI; add FAIR Signposting and a DOI on deposit;
ship a zipped crate; Workflow Run Crate (the pipeline as a `ComputationalWorkflow`). Keep the
crate layout (mirrors the run folder).
