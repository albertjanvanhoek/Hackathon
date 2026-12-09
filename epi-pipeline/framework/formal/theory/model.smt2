;; model.smt2 — obligations for stage 'model' (03_model).
;; Facts: spec_facts() + model_facts() from estimates.csv, model_report.json and the
;; upstream incidence series. Infinite durations are carried as explicit flags.
;; The statistical refit itself is done by the stage validator; Z3 checks the relations.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=estimate_table_well_formed kind=instance
;; @desc estimates.csv has exactly one growth rate, one duration (doubling or halving) and one R.
(push 1)
(echo "@obligation estimate_table_well_formed")
(assert (not (and (= n_estimate_rows 3) (= n_param_growth 1) (= n_param_duration 1) (= n_param_R 1))))
(check-sat)
(pop 1)

;; @obligation id=intervals_ordered kind=instance
;; @desc lower <= estimate <= upper for r and for R.
(push 1)
(echo "@obligation intervals_ordered")
(assert (not (and (<= r_lo r_est) (<= r_est r_hi) (<= R_lo R_est) (<= R_est R_hi))))
(check-sat)
(pop 1)

;; @obligation id=duration_matches_sign kind=instance
;; @desc A doubling time is reported when r > 0 and a halving time when r < 0.
(push 1)
(echo "@obligation duration_matches_sign")
(assert (not (and (=> (> r_est 0.0) dur_is_doubling) (=> (< r_est 0.0) (not dur_is_doubling)))))
(check-sat)
(pop 1)

;; @obligation id=duration_consistent_with_r kind=instance
;; @desc Each duration bound equals log(2)/|r| at the matching growth bound (to 1e-9), or is infinite exactly when that bound has the wrong sign.
(push 1)
(echo "@obligation duration_consistent_with_r")
(define-fun dur_ok ((inf Bool) (d Real) (rr Real)) Bool
  (ite (> rr 0.0) (and (not inf) (<= (absr (- (* d rr) ln2)) 0.000000001)) inf))
(assert (not (ite dur_is_doubling
                  (and (dur_ok dur_est_inf dur_est r_est) (dur_ok dur_lo_inf dur_lo r_hi) (dur_ok dur_hi_inf dur_hi r_lo))
                  (and (dur_ok dur_est_inf dur_est (- r_est)) (dur_ok dur_lo_inf dur_lo (- r_lo)) (dur_ok dur_hi_inf dur_hi (- r_hi))))))
(check-sat)
(pop 1)

;; @obligation id=duration_positive_ordered kind=instance
;; @desc Finite durations are positive and lower <= estimate <= upper (an infinite bound only above a finite one).
(push 1)
(echo "@obligation duration_positive_ordered")
(assert (not (and (or dur_lo_inf (> dur_lo 0.0)) (or dur_est_inf (> dur_est 0.0)) (or dur_hi_inf (> dur_hi 0.0))
                  (=> dur_lo_inf (and dur_est_inf dur_hi_inf)) (=> dur_est_inf dur_hi_inf)
                  (=> (and (not dur_lo_inf) (not dur_est_inf)) (<= dur_lo dur_est))
                  (=> (and (not dur_est_inf) (not dur_hi_inf)) (<= dur_est dur_hi)))))
(check-sat)
(pop 1)

;; @obligation id=R_side_of_one kind=instance
;; @desc R, and each of its bounds, is above / at / below 1 exactly when the matching r is above / at / below 0.
(push 1)
(echo "@obligation R_side_of_one")
(define-fun side_ok ((rr Real) (RR Real)) Bool
  (and (= (> rr 0.0) (> RR 1.0)) (= (< rr 0.0) (< RR 1.0))))
(assert (not (and (side_ok r_est R_est) (side_ok r_lo R_lo) (side_ok r_hi R_hi))))
(check-sat)
(pop 1)

;; @obligation id=window_within_observation kind=instance
;; @desc The fit window starts at or after the first onset day and ends before the truncated days.
(push 1)
(echo "@obligation window_within_observation")
(assert (not (and (<= series_first win0) (< win0 win1) (<= win1 (- cutoff trunc_days)) (= report_trunc_days trunc_days))))
(check-sat)
(pop 1)

;; @obligation id=window_as_specified kind=instance
;; @desc The fit window is the one in the spec (and the protocol time frame): auto = first onset to cutoff - truncation.
(push 1)
(echo "@obligation window_as_specified")
(assert (not (ite fit_window_auto
                  (and (= win0 series_first) (= win1 (- cutoff trunc_days)))
                  (and (= win0 fit_w0) (= win1 fit_w1)))))
(check-sat)
(pop 1)

;; ---- v0.9: outcome handling, imputation and nowcast -------------------------------------------
;; Facts: the spec's handling codes (oh_*, adj_M, adj_max_delay); the model's own account (rep_*,
;; imp_before); the series it fitted (03_model/imputations.csv) grouped by day (day_rows, day_known_sum,
;; day_imputed_sum, day_p_sum, day_p_min, day_p_max) and by imputation (imp_imputed_total); the upstream
;; daily outcome (daily) and the cases with a report date but no onset date (ro_missing_with_report,
;; 02_analyse/report_onset_counts.csv). Identities per row are the stage validator's job.

;; @obligation id=adjustment_as_protocol kind=instance
;; @desc The model used the outcome handling of the spec (and protocol) and fitted exactly M series, numbered 1..M (M = 1 when nothing is imputed or nowcast).
(push 1)
(echo "@obligation adjustment_as_protocol")
(assert (not (and (= rep_oh_basis oh_basis) (= rep_oh_missing oh_missing) (= rep_oh_recent oh_recent)
                  (= rep_n_series adj_M) (= n_imp_ids adj_M) (= imp_min_id 1) (= imp_max_id adj_M))))
(check-sat)
(pop 1)

;; @obligation id=imputation_conserves_cases kind=instance
;; @desc Every series has exactly one row per day of the outcome series; on every day the series together hold M times the upstream known count (none imputed without imputation); per series, imputed onsets in and before the series add up to the cases reported without onset date.
(push 1)
(echo "@obligation imputation_conserves_cases")
(assert (not (and (= n_imp_rows (* adj_M n_series_days)) (= n_imp_rows n_imp_distinct)
                  (forall ((x Int)) (= (imp_day x) (and (<= series_first x) (<= x cutoff))))
                  (forall ((x Int)) (=> (imp_day x)
                    (and (= (day_rows x) adj_M) (= (day_known_sum x) (* adj_M (daily x)))
                         (>= (day_imputed_sum x) 0) (=> (= oh_missing 0) (= (day_imputed_sum x) 0)))))
                  (forall ((m Int)) (=> (<= 1 m adj_M)
                    (and (>= (imp_before m) 0)
                         (= (+ (imp_imputed_total m) (imp_before m)) (ite (= oh_missing 1) ro_missing_with_report 0))))))))
(check-sat)
(pop 1)

;; @obligation id=nowcast_fraction_valid kind=instance
;; @desc On every day all expected fractions reported lie in (0, 1]; they are 1 without nowcast and for days at least the maximum delay before the cutoff; their mean over the series does not increase towards the cutoff.
(push 1)
(echo "@obligation nowcast_fraction_valid")
(assert (not (forall ((x Int)) (=> (imp_day x)
               (and (< 0.0 (day_p_min x)) (<= (day_p_min x) (day_p_max x)) (<= (day_p_max x) 1.0)
                    (=> (= oh_recent 0) (= (day_p_min x) 1.0))
                    (=> (<= x (- cutoff adj_max_delay)) (= (day_p_min x) 1.0))
                    (=> (< x cutoff) (<= (day_p_sum (+ x 1)) (day_p_sum x))))))))
(check-sat)
(pop 1)

;; @obligation id=observation_drift_by_rule kind=instance
;; @desc The drift flag the verdict will use is observation_drift_of (core.smt2) applied to the protocol's outcome handling and the model's two diagnostics.
(push 1)
(echo "@obligation observation_drift_by_rule")
(assert (not (= rep_observation_drift (observation_drift_of oh_basis oh_missing oh_recent rep_completeness_drift rep_delay_drift))))
(check-sat)
(pop 1)
