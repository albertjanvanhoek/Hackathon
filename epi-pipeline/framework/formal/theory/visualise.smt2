;; visualise.smt2 — obligations for stage 'visualise' (04_visualise).
;; Facts: spec_facts() + visualise_facts() from epicurve_data.csv (what is drawn) and the
;; upstream incidence tables.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=epicurve_equals_weekly kind=instance
;; @desc The plotted weeks are exactly the weekly incidence weeks, each with the same count.
(push 1)
(echo "@obligation epicurve_equals_weekly")
(assert (not (and (= n_epi_rows n_epi_distinct)
                  (forall ((w Int)) (= (epi_week w) (is_week_start w)))
                  (forall ((w Int)) (=> (epi_week w) (= (epi_cases w) (weekly w)))))))
(check-sat)
(pop 1)

;; @obligation id=epicurve_total_equals_outcome kind=instance
;; @desc The total drawn equals the total of the daily outcome series.
(push 1)
(echo "@obligation epicurve_total_equals_outcome")
(assert (not (= epi_total daily_total)))
(check-sat)
(pop 1)

;; @obligation id=incomplete_weeks_marked kind=instance
;; @desc Exactly the weeks that overlap the truncated period are marked incomplete.
(push 1)
(echo "@obligation incomplete_weeks_marked")
(assert (not (forall ((w Int)) (=> (epi_week w) (= (epi_incomplete w) (>= (+ w 6) (+ (- cutoff trunc_days) 1)))))))
(check-sat)
(pop 1)
