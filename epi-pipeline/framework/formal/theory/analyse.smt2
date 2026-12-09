;; analyse.smt2 — obligations for stage 'analyse' (02_analyse).
;; Facts: spec_facts() + analyse_facts(). The population sums (pop_count, pop_onset_on, pop_outcome_on, ...)
;; apply the formal predicate in_population (peco.smt2) to every distinct record pattern of
;; 01_clean/clean.csv; the outputs (daily, weekly, comp_*) are the stage's tables.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=population_count_matches_predicate kind=instance
;; @desc The case counts in summary.json equal the formal population predicate evaluated over the cleaned records.
(push 1)
(echo "@obligation population_count_matches_predicate")
(assert (not (and (= reported_n_cases pop_count) (= reported_n_with_onset pop_onset_count))))
(check-sat)
(pop 1)

;; @obligation id=daily_outcome_matches_predicate kind=instance
;; @desc For every day, the daily count equals the number of population records with that outcome date (onset, or report when the question counts by report date); none fall outside the series.
(push 1)
(echo "@obligation daily_outcome_matches_predicate")
(assert (not (and (forall ((x Int)) (=> (and (<= day_first x) (<= x day_last)) (= (daily x) (pop_outcome_on x))))
                  (forall ((x Int)) (=> (or (< x day_first) (> x day_last)) (= (pop_outcome_on x) 0)))
                  (> (pop_outcome_on day_first) 0))))
(check-sat)
(pop 1)

;; @obligation id=daily_series_contiguous_to_cutoff kind=instance
;; @desc The daily series has one row per day from the first onset to the cutoff.
(push 1)
(echo "@obligation daily_series_contiguous_to_cutoff")
(assert (not (and (= day_last cutoff) (= n_daily_rows (+ (- day_last day_first) 1)) (= n_daily_rows n_daily_distinct)
                  (forall ((x Int)) (=> (and (<= day_first x) (<= x day_last)) (has_daily_row x))))))
(check-sat)
(pop 1)

;; @obligation id=weekly_is_sum_of_daily kind=instance
;; @desc Weekly rows are exactly the ISO weeks of the series and each equals the sum of its seven days.
(push 1)
(echo "@obligation weekly_is_sum_of_daily")
(assert (not (and (= n_weekly_rows n_weekly_distinct)
                  (forall ((w Int)) (=> (is_week_start w)
                    (and (= (monday w) w) (<= w day_last) (>= (+ w 6) day_first)
                         (= (weekly w) (+ (daily w) (daily (+ w 1)) (daily (+ w 2)) (daily (+ w 3))
                                          (daily (+ w 4)) (daily (+ w 5)) (daily (+ w 6)))))))
                  (forall ((x Int)) (=> (and (<= day_first x) (<= x day_last)) (is_week_start (monday x)))))))
(check-sat)
(pop 1)

;; @obligation id=completeness_matches_predicate kind=instance
;; @desc Per report week, cases and cases with onset equal the population counts; proportions are in [0,1] and match k/n.
(push 1)
(echo "@obligation completeness_matches_predicate")
(assert (not (and (= n_comp_rows n_comp_distinct)
                  (forall ((w Int)) (=> (comp_week w)
                    (and (= (comp_n w) (pop_report_week_n w)) (= (comp_k w) (pop_report_week_k w))
                         (<= 0 (comp_k w)) (<= (comp_k w) (comp_n w)) (> (comp_n w) 0)
                         (<= 0.0 (comp_prop w)) (<= (comp_prop w) 1.0)
                         (<= (absr (- (* (comp_prop w) (to_real (comp_n w))) (to_real (comp_k w))))
                             (* 0.00051 (to_real (comp_n w)))))))
                  (forall ((w Int)) (=> (> (pop_report_week_n w) 0) (comp_week w))))))
(check-sat)
(pop 1)

;; @obligation id=report_onset_matches_predicate kind=instance
;; @desc report_onset_counts.csv holds every population case once: its total, its counts per onset day and per report week, and its cases with a report date but no onset date equal the predicate's; no row is empty.
(push 1)
(echo "@obligation report_onset_matches_predicate")
(assert (not (and (= ro_total pop_count) (>= ro_min_cases 1)
                  (forall ((x Int)) (= (ro_onset_on x) (pop_onset_on x)))
                  (forall ((w Int)) (= (ro_report_week_n w) (pop_report_week_n w)))
                  (= ro_missing_with_report pop_missing_with_report))))
(check-sat)
(pop 1)

;; @obligation id=missingness_counts_match_predicate kind=instance
;; @desc In missingness.csv, every district and sex level present in the population has a row, and each row's cases and cases with onset date equal the predicate's counts.
(push 1)
(echo "@obligation missingness_counts_match_predicate")
(assert (not (and (forall ((d String)) (=> (or (ms_district_level d) (> (pop_district_n d) 0))
                                          (and (ms_district_level d) (= (ms_district_n d) (pop_district_n d)) (= (ms_district_k d) (pop_district_k d)))))
                  (forall ((s String)) (=> (or (ms_sex_level s) (> (pop_sex_n s) 0))
                                          (and (ms_sex_level s) (= (ms_sex_n s) (pop_sex_n s)) (= (ms_sex_k s) (pop_sex_k s))))))))
(check-sat)
(pop 1)
