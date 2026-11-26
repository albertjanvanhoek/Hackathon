;; clean.smt2 — obligations for stage 'clean' (01_clean).
;; Facts: spec_facts() + clean_facts(): counts taken from the raw snapshot itself (not from the
;; stage's report), the ledger, and the distinct values / ranges found in clean.csv.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=rows_reconciled kind=instance
;; @desc raw rows = clean rows + duplicates + rows without id; removals in the ledger equal those counted from the raw file.
(push 1)
(echo "@obligation rows_reconciled")
(assert (not (and (= n_raw (+ n_clean n_ledger_duplicates n_ledger_no_id))
                  (= n_ledger_no_id n_raw_no_id)
                  (= n_clean n_raw_distinct_ids))))
(check-sat)
(pop 1)

;; @obligation id=case_ids_unique kind=instance
;; @desc Every case id occurs once in clean.csv.
(push 1)
(echo "@obligation case_ids_unique")
(assert (not (= n_clean_distinct_ids n_clean)))
(check-sat)
(pop 1)

;; @obligation id=categorical_values_in_domain kind=instance
;; @desc Every district and sex value in clean.csv is in its data-dictionary domain.
(push 1)
(echo "@obligation categorical_values_in_domain")
(assert (not (and (forall ((d String)) (=> (seen_district d) (dom_district d)))
                  (forall ((s String)) (=> (seen_sex s) (dom_sex s))))))
(check-sat)
(pop 1)

;; @obligation id=age_in_domain kind=instance
;; @desc Every non-missing age is numeric and in [0, age_max].
(push 1)
(echo "@obligation age_in_domain")
(assert (not (and (= n_age_nonnumeric 0)
                  (or (= n_age_known 0) (and (<= 0.0 age_seen_min) (<= age_seen_max age_max))))))
(check-sat)
(pop 1)

;; @obligation id=dates_in_domain kind=instance
;; @desc Every non-missing onset and report date is ISO formatted and within [onset_min, cutoff].
(push 1)
(echo "@obligation dates_in_domain")
(assert (not (and (= n_onset_not_iso 0) (= n_report_not_iso 0)
                  (or (= n_onset_known 0) (and (<= onset_min onset_seen_min) (<= onset_seen_max cutoff)))
                  (or (= n_report_known 0) (and (<= onset_min report_seen_min) (<= report_seen_max cutoff))))))
(check-sat)
(pop 1)
