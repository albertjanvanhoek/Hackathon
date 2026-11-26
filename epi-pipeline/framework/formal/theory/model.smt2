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
