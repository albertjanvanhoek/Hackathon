;; spec.smt2 — preflight obligations on the analysis spec (before any run folder exists).
;; Facts: spec_facts() in framework/formal/facts.R. A failure here stops the run with exit 4.

;; @obligation id=facts_consistent kind=consistency
;; @desc The spec facts are satisfiable (vacuity guard for every obligation below).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=onset_window_ordered kind=instance
;; @desc The plausible onset window [onset_min, cutoff] is non-empty.
(push 1)
(echo "@obligation onset_window_ordered")
(assert (not (< onset_min cutoff)))
(check-sat)
(pop 1)

;; @obligation id=truncation_shorter_than_observation kind=instance
;; @desc 0 <= right-truncation days < length of the plausible observation window.
(push 1)
(echo "@obligation truncation_shorter_than_observation")
(assert (not (and (<= 0 trunc_days) (< trunc_days (- cutoff onset_min)))))
(check-sat)
(pop 1)

;; @obligation id=age_bands_cover_range kind=instance
;; @desc Age bands start at 0, are strictly increasing and reach at least age_max.
(push 1)
(echo "@obligation age_bands_cover_range")
(assert (not (and (>= n_age_bands 2)
                  (= (age_band 0) 0.0)
                  (>= (age_band (- n_age_bands 1)) age_max)
                  (forall ((i Int)) (=> (and (<= 0 i) (< i (- n_age_bands 1)))
                                        (< (age_band i) (age_band (+ i 1))))))))
(check-sat)
(pop 1)

;; @obligation id=generation_interval_positive kind=instance
;; @desc Generation interval mean and sd are strictly positive.
(push 1)
(echo "@obligation generation_interval_positive")
(assert (not (and (> gi_mean 0.0) (> gi_sd 0.0))))
(check-sat)
(pop 1)

;; @obligation id=drift_threshold_in_unit_interval kind=instance
;; @desc The completeness-drift threshold lies in (0, 1].
(push 1)
(echo "@obligation drift_threshold_in_unit_interval")
(assert (not (and (> drift_threshold 0.0) (<= drift_threshold 1.0))))
(check-sat)
(pop 1)

;; @obligation id=fit_window_valid kind=instance
;; @desc An explicit fit window lies inside [onset_min, cutoff - truncation] and is non-empty.
(push 1)
(echo "@obligation fit_window_valid")
(assert (not (or fit_window_auto
                 (and (<= onset_min fit_w0) (< fit_w0 fit_w1) (<= fit_w1 (- cutoff trunc_days))))))
(check-sat)
(pop 1)

;; @obligation id=population_within_reference kind=instance
;; @desc Every listed population district and sex code exists; an age range lies in [0, age_max].
(push 1)
(echo "@obligation population_within_reference")
(assert (not (and (forall ((d String)) (=> (pop_district_listed d) (dom_district d)))
                  (forall ((s String)) (=> (pop_sex_listed s) (dom_sex s)))
                  (or pop_age_all (and (<= 0.0 pop_age_lo) (<= pop_age_lo pop_age_hi) (<= pop_age_hi age_max))))))
(check-sat)
(pop 1)

;; @obligation id=population_nonvacuous kind=witness
;; @desc Some admissible case (district, sex, age in their domains) belongs to the population.
(push 1)
(echo "@obligation population_nonvacuous")
(declare-const w_d String)
(declare-const w_s String)
(declare-const w_ak Bool)
(declare-const w_a Real)
(assert (and (dom_district w_d) (dom_sex w_s) (=> w_ak (and (<= 0.0 w_a) (<= w_a age_max)))
             (in_population w_d w_s w_ak w_a)))
(check-sat)
(pop 1)

;; @obligation id=checkpoints_are_stages kind=instance
;; @desc Every checkpoint names a pipeline stage.
(push 1)
(echo "@obligation checkpoints_are_stages")
(assert (not (forall ((s String)) (=> (is_checkpoint s) (is_stage s)))))
(check-sat)
(pop 1)

;; @obligation id=outcome_handling_consistent kind=instance
;; @desc The outcome handling (v0.9) uses known codes; counting by report date imputes and nowcasts nothing; the adjustment parameters are in range and the model fits M >= 2 series exactly when something is imputed or nowcast.
(push 1)
(echo "@obligation outcome_handling_consistent")
(assert (not (and (<= 0 oh_basis 1) (<= 0 oh_missing 1) (<= 0 oh_recent 1)
                  (=> (= oh_basis 1) (and (= oh_missing 0) (= oh_recent 0)))
                  (<= 2 adj_imputations 200) (<= 1 adj_max_delay 120) (<= 1 adj_donor_window 60) (<= 1 adj_min_donors)
                  (> adj_delay_drift_days 0.0)
                  (= adj_M (ite (or (= oh_missing 1) (= oh_recent 1)) adj_imputations 1)))))
(check-sat)
(pop 1)
