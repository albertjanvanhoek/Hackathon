;; package.smt2 — obligations for stage 'package' (06_package): the RO-Crate.
;; Facts: package_facts(): the files present in 06_package/crate/, the entities in its
;; ro-crate-metadata.json, checksums recomputed from the files, the headers of every included
;; table, the crate's data dictionary and the formal and semantic results it carries.
;; The packaging policy (what must be in the crate, what is row level) is defined here.

;; Validators and the semantic layer may be disabled in an evaluation run (architecture.yaml);
;; the run's recorded configuration (manifest.json: components) enters as the facts
;; validator_enabled and semantic_enabled. Z3 itself is enabled whenever this set runs.
(define-fun validation_file ((p String)) Bool
  (or (= p "00_protocol/validation.json") (= p "01_clean/validation.json") (= p "02_analyse/validation.json")
      (= p "03_model/validation.json") (= p "04_visualise/validation.json") (= p "05_report/validation.json")))
(define-fun semantic_file ((p String)) Bool
  (or (= p "semantic/README.md") (= p "semantic/verify.sh") (= p "semantic/ontology/epi.ttl")
      (= p "semantic/shapes/protocol.ttl") (= p "semantic/shapes/package.ttl")
      (= p "semantic/context/ro-crate-1.2-subset.jsonld")))
(define-fun base_required_file ((p String)) Bool
  (or (= p "ro-crate-metadata.json") (= p "ro-crate-preview.html") (= p "README.md")
      (= p "input/spec.yaml") (= p "manifest.json") (= p "log.jsonl")
      (= p "00_protocol/question.json") (= p "00_protocol/protocol.md")
      (= p "00_protocol/data_dictionary.csv") (= p "00_protocol/data_dictionary.json")
      (= p "01_clean/cleaning_report.json")
      (= p "02_analyse/incidence_daily.csv") (= p "02_analyse/incidence_weekly.csv")
      (= p "02_analyse/completeness_weekly.csv") (= p "02_analyse/summary.json")
      (= p "03_model/estimates.csv") (= p "03_model/model_fit.csv") (= p "03_model/model_report.json")
      (= p "04_visualise/epicurve_data.csv") (= p "04_visualise/epicurve.png") (= p "04_visualise/growth_fit.png")
      (= p "05_report/results.json") (= p "05_report/report.md")
      (= p "materials/contracts.yaml") (= p "materials/dictionary.yaml") (= p "materials/run_pipeline.R")
      (= p "formal/verify.sh") (= p "formal/README.md")
      (= p "formal/theory/core.smt2") (= p "formal/theory/peco.smt2")
      (= p "materials/framework/semantic/check.py") (= p "materials/framework/semantic/kg.py")))
(define-fun required_file ((p String)) Bool
  (or (base_required_file p) (and validator_enabled (validation_file p)) (and semantic_enabled (semantic_file p))))

;; row-level files: contain case ids or raw values
(define-fun row_level_file ((p String)) Bool
  (or (= p "input/raw.csv") (= p "01_clean/clean.csv") (= p "01_clean/ledger.csv") (= p "01_clean/flags.csv")))

;; formal sets that must be carried, passed, by the crate (the package set itself is recorded
;; in the run folder: a crate cannot contain the checksums of its own verification)
(define-fun required_formal_set ((s String)) Bool
  (or (= s "spec") (= s "learning") (= s "protocol") (= s "clean") (= s "analyse") (= s "model") (= s "visualise") (= s "report")))

;; semantic sets (OWL 2 RL + SHACL, framework/semantic/) that must be carried, passed, by the crate.
;; As for Z3, the package set's own semantic result stays in the run folder.
(define-fun required_semantic_set ((s String)) Bool (= s "protocol"))

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=required_contents_present kind=instance
;; @desc Every required file (data, dictionary, protocol, materials, metadata, formalisation, report) is in the crate.
(push 1)
(echo "@obligation required_contents_present")
(assert (not (forall ((p String)) (=> (required_file p) (crate_file p)))))
(check-sat)
(pop 1)

;; @obligation id=every_file_described kind=instance
;; @desc Every file in the crate (except the metadata document and its HTML preview) is a data entity, and every data entity exists.
(push 1)
(echo "@obligation every_file_described")
(assert (not (forall ((p String)) (= (described_file p) (and (crate_file p) (not (= p "ro-crate-metadata.json"))
                                                                         (not (= p "ro-crate-preview.html")))))))
(check-sat)
(pop 1)

;; @obligation id=checksums_match kind=instance
;; @desc For every data entity the recorded sha256 and contentSize equal those of the file.
(push 1)
(echo "@obligation checksums_match")
(assert (not (forall ((p String)) (=> (described_file p) (checksum_ok p)))))
(check-sat)
(pop 1)

;; @obligation id=tables_fully_described kind=instance
;; @desc Every column of every included table has a data-dictionary entry, and every table is linked to its variables.
(push 1)
(echo "@obligation tables_fully_described")
(assert (not (and (forall ((p String) (c String)) (=> (table_col p c) (dict_col p c)))
                  (forall ((p String)) (=> (table_file p) (has_variables p))))))
(check-sat)
(pop 1)

;; @obligation id=required_metadata_present kind=instance
;; @desc The crate declares RO-Crate 1.2 and the Process Run Crate profile, and has name, description, date, licence, creator and keywords.
(push 1)
(echo "@obligation required_metadata_present")
(assert (not (and conforms_rocrate_1_2 conforms_process_run_crate has_name has_description has_date_published
                  has_license has_creator has_keywords has_research_question)))
(check-sat)
(pop 1)

;; @obligation id=upstream_formal_passed kind=instance
;; @desc Every required formal set is in the crate (instance, Z3 output, result) and passed.
(push 1)
(echo "@obligation upstream_formal_passed")
(assert (not (forall ((s String)) (=> (required_formal_set s) (and (formal_set_included s) (formal_set_passed s))))))
(check-sat)
(pop 1)

;; @obligation id=upstream_semantic_passed kind=instance
;; @desc If the semantic layer ran, every required semantic set is in the crate (knowledge graph, SHACL report, result) and passed: Z3 checks the SHACL verdicts. If it did not run, the crate carries no semantic results.
(push 1)
(echo "@obligation upstream_semantic_passed")
(assert (not (forall ((s String)) (ite semantic_enabled
                                       (=> (required_semantic_set s) (and (semantic_set_included s) (semantic_set_passed s)))
                                       (not (semantic_set_included s))))))
(check-sat)
(pop 1)

;; @obligation id=row_level_policy_respected kind=instance
;; @desc Row-level files are included iff the spec says include; otherwise they are absent and described as withheld.
(push 1)
(echo "@obligation row_level_policy_respected")
(assert (not (forall ((p String)) (=> (row_level_file p)
                                      (ite row_level_include (crate_file p) (and (not (crate_file p)) (withheld p)))))))
(check-sat)
(pop 1)

;; @obligation id=provenance_covers_stages kind=instance
;; @desc There is a complete CreateAction (instrument, object, result, start, end) for every stage before 'package'.
(push 1)
(echo "@obligation provenance_covers_stages")
(assert (not (forall ((s String)) (=> (prior_stage s) (action_for_stage s)))))
(check-sat)
(pop 1)
