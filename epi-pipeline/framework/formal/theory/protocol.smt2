;; protocol.smt2 — obligations for stage 'protocol' (00_protocol): the formal research question
;; and the data dictionary, fixed before any data is processed.
;; Facts: spec_facts() + protocol_facts() (from 00_protocol/question.json and
;; 00_protocol/data_dictionary.csv, compared with contracts.yaml and the spec).

;; @obligation id=facts_consistent kind=consistency
;; @desc The spec and protocol facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; ---- theorems: hold for all data ---------------------------------------------------

;; @obligation id=verdict_rule_partition kind=theorem
;; @desc For every interval lo <= hi and drift flag exactly one verdict condition holds and verdict_of returns it.
(push 1)
(echo "@obligation verdict_rule_partition")
(declare-const lo Real)
(declare-const hi Real)
(declare-const drift Bool)
(define-fun c_uo () Bool drift)
(define-fun c_g () Bool (and (not drift) (> lo 0.0)))
(define-fun c_d () Bool (and (not drift) (< hi 0.0)))
(define-fun c_u () Bool (and (not drift) (<= lo 0.0) (>= hi 0.0)))
(assert (<= lo hi))
(assert (not (and (or c_uo c_g c_d c_u)
                  (not (and c_uo c_g)) (not (and c_uo c_d)) (not (and c_uo c_u))
                  (not (and c_g c_d)) (not (and c_g c_u)) (not (and c_d c_u))
                  (= (= (verdict_of lo hi drift) uncertain_observation) c_uo)
                  (= (= (verdict_of lo hi drift) growing) c_g)
                  (= (= (verdict_of lo hi drift) declining) c_d)
                  (= (= (verdict_of lo hi drift) uncertain) c_u))))
(check-sat)
(pop 1)

;; @obligation id=verdict_licenses_one_primary_claim kind=theorem
;; @desc Every verdict licenses exactly one primary claim about the estimand.
(push 1)
(echo "@obligation verdict_licenses_one_primary_claim")
(declare-const v Verdict)
(define-fun a1 () Bool (licensed_increasing v))
(define-fun a2 () Bool (licensed_decreasing v))
(define-fun a3 () Bool (licensed_uncertain v))
(define-fun a4 () Bool (licensed_reporting_artifact v))
(assert (not (and (or a1 a2 a3 a4)
                  (not (and a1 a2)) (not (and a1 a3)) (not (and a1 a4))
                  (not (and a2 a3)) (not (and a2 a4)) (not (and a3 a4)))))
(check-sat)
(pop 1)

;; @obligation id=outbreak_claim_requires_untestable_assumption kind=theorem
;; @desc An outbreak-level claim is licensed only if stable case ascertainment is assumed.
(push 1)
(echo "@obligation outbreak_claim_requires_untestable_assumption")
(declare-const v Verdict)
(declare-const asc Bool)
(assert (not (and (=> (licensed_outbreak_growing v asc) asc)
                  (=> (licensed_outbreak_declining v asc) asc))))
(check-sat)
(pop 1)

;; @obligation id=outbreak_claim_not_entailed_by_data kind=witness
;; @desc Evidence that yields 'growing' is consistent with the outbreak claim being unlicensed.
(push 1)
(echo "@obligation outbreak_claim_not_entailed_by_data")
(declare-const lo Real)
(declare-const hi Real)
(declare-const asc Bool)
(assert (and (<= lo hi) (= (verdict_of lo hi false) growing)
             (not (licensed_outbreak_growing (verdict_of lo hi false) asc))))
(check-sat)
(pop 1)

;; @obligation id=duration_positive_ordered kind=theorem
;; @desc For any interval not containing 0, log(2)/|r| at the bounds is positive and ordered around the estimate.
(push 1)
(echo "@obligation duration_positive_ordered")
(declare-const lo Real)
(declare-const r Real)
(declare-const hi Real)
(assert (and (<= lo r) (<= r hi) (or (> lo 0.0) (< hi 0.0))))
(assert (not (ite (> lo 0.0)
                  (and (< 0.0 (/ ln2 hi)) (<= (/ ln2 hi) (/ ln2 r)) (<= (/ ln2 r) (/ ln2 lo)))
                  (and (< 0.0 (/ ln2 (- lo))) (<= (/ ln2 (- lo)) (/ ln2 (- r))) (<= (/ ln2 (- r)) (/ ln2 (- hi)))))))
(check-sat)
(pop 1)

;; @obligation id=R_same_side_of_one kind=theorem
;; @desc For any strictly increasing R(r) with R(0) = 1 (Wallinga-Lipsitch is one), R > 1 iff r > 0 and R < 1 iff r < 0.
(push 1)
(echo "@obligation R_same_side_of_one")
(declare-fun Rf (Real) Real)
(assert (forall ((x Real) (y Real)) (=> (< x y) (< (Rf x) (Rf y)))))
(assert (= (Rf 0.0) 1.0))
(declare-const x Real)
(assert (not (and (= (> (Rf x) 1.0) (> x 0.0)) (= (< (Rf x) 1.0) (< x 0.0)))))
(check-sat)
(pop 1)

;; ---- instance: the protocol written for this run ------------------------------------------

;; @obligation id=population_matches_spec kind=instance
;; @desc The operational population in question.json is exactly the spec's population on the admissible domain.
(push 1)
(echo "@obligation population_matches_spec")
(assert (not (and (forall ((d String)) (=> (dom_district d) (= (q_pop_district d) (pop_district d))))
                  (forall ((s String)) (=> (dom_sex s) (= (q_pop_sex s) (pop_sex s))))
                  (= q_pop_age_all pop_age_all)
                  (or pop_age_all (and (= q_pop_age_lo pop_age_lo) (= q_pop_age_hi pop_age_hi))))))
(check-sat)
(pop 1)

;; @obligation id=exposure_comparator_contrast kind=instance
;; @desc Exposure and comparator are distinct onset days exactly one day apart (contrast of the per-day rate ratio).
(push 1)
(echo "@obligation exposure_comparator_contrast")
(assert (not (and (not (= exposure_offset comparator_offset)) (= (- exposure_offset comparator_offset) 1))))
(check-sat)
(pop 1)

;; @obligation id=time_frame_within_observation kind=instance
;; @desc The time frame in question.json is the spec's fit window, or for 'auto' ends at cutoff minus truncation.
(push 1)
(echo "@obligation time_frame_within_observation")
(assert (not (and (= q_tf_auto fit_window_auto)
                  (=> q_tf_auto (and (= q_tf_end (- cutoff trunc_days)) (< onset_min q_tf_end)))
                  (=> (not q_tf_auto) (and (= q_tf_start fit_w0) (= q_tf_end fit_w1)
                                           (<= onset_min q_tf_start) (< q_tf_start q_tf_end)
                                           (<= q_tf_end (- cutoff trunc_days)))))))
(check-sat)
(pop 1)

;; @obligation id=dictionary_matches_contract kind=instance
;; @desc The data dictionary has an entry for every contract column (and raw mapped column) and no others.
(push 1)
(echo "@obligation dictionary_matches_contract")
(assert (not (forall ((f String) (c String)) (= (dict_col f c) (contract_col f c)))))
(check-sat)
(pop 1)

;; @obligation id=peco_variables_in_dictionary kind=instance
;; @desc Every variable the PECO definitions refer to is defined in the data dictionary.
(push 1)
(echo "@obligation peco_variables_in_dictionary")
(assert (not (forall ((f String) (c String)) (=> (peco_var f c) (dict_col f c)))))
(check-sat)
(pop 1)

;; @obligation id=dictionary_domains_match_spec kind=instance
;; @desc Categorical domains in the dictionary are non-empty and the district and sex domains equal the spec's.
(push 1)
(echo "@obligation dictionary_domains_match_spec")
(assert (not (and (forall ((f String) (c String)) (=> (dict_categorical f c) (exists ((v String)) (dict_value f c v))))
                  (forall ((v String)) (= (dict_value "01_clean/clean.csv" "district" v) (dom_district v)))
                  (forall ((v String)) (= (dict_value "01_clean/clean.csv" "sex" v) (dom_sex v))))))
(check-sat)
(pop 1)
