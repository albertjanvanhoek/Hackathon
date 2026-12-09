;; core.smt2 — shared definitions for every obligation set (no obligations here).
;; Part of the epi-pipeline formal layer (framework/formal/). SMT-LIB 2.6.
;;
;; Conventions: dates are Int day numbers since 1970-01-01; reals are exact decimals.

;; ---- decision rule -----------------------------------------------------------------
;; The verdict is derived by rule from the 95% interval of the growth rate r (lo, hi) and the
;; onset-date completeness diagnostic (drift). This is the only place the rule is defined;
;; skills/epi-report implements it and the report obligations check that it was applied.
(declare-datatypes ((Verdict 0)) (((uncertain_observation) (growing) (declining) (uncertain))))

(define-fun verdict_of ((lo Real) (hi Real) (drift Bool)) Verdict
  (ite drift uncertain_observation
    (ite (> lo 0.0) growing
      (ite (< hi 0.0) declining uncertain))))

;; ---- claim licensing ---------------------------------------------------------------
;; Primary claims (about recorded cases with a known onset date, the estimand) are licensed
;; by exactly one verdict each.
(define-fun licensed_increasing ((v Verdict)) Bool (= v growing))
(define-fun licensed_decreasing ((v Verdict)) Bool (= v declining))
(define-fun licensed_uncertain ((v Verdict)) Bool (= v uncertain))
(define-fun licensed_reporting_artifact ((v Verdict)) Bool (= v uncertain_observation))

;; Outbreak-level claims additionally need stable case ascertainment, which linelist data
;; cannot test. It is never a fact; it enters obligations as a free Bool.
(define-fun licensed_outbreak_growing ((v Verdict) (ascertainment_stable Bool)) Bool
  (and (= v growing) ascertainment_stable))
(define-fun licensed_outbreak_declining ((v Verdict) (ascertainment_stable Bool)) Bool
  (and (= v declining) ascertainment_stable))

;; ---- constants and calendar ------------------------------------------------------------
(define-const ln2 Real 0.693147180559945309417232121458)
;; Monday of the ISO week containing day d (day 4 = 1970-01-05 is a Monday)
(define-fun monday ((d Int)) Int (- d (mod (- d 4) 7)))
(define-fun absr ((x Real)) Real (ite (< x 0.0) (- x) x))

;; ---- hypotheses (v0.8) ---------------------------------------------------------------------
;; A hypothesis, stated in the spec before the data and fixed at the protocol checkpoint, names a
;; region for the growth rate r. Kinds: 1 at_least (r >= a), 2 at_most (r <= a), 3 between
;; (a <= r <= b), 4 outside (r < a or r > b). One-sided kinds carry b = a.
;; Its outcome follows by rule from the 95% interval [lo, hi] of r and the drift flag. This is the
;; only place the rule is defined; skills/epi-report implements it, the report obligations check it.
(declare-datatypes ((HypOutcome 0)) (((h_none) (h_not_assessable) (h_supported) (h_contradicted) (h_inconclusive))))

;; plausible range of r per day: a hypothesis must be falsifiable inside it
(define-const r_plausible_lo Real (- 1.0))
(define-const r_plausible_hi Real 1.0)

(define-fun region_well_formed ((k Int) (a Real) (b Real)) Bool
  (and (<= 1 k 4)
       (=> (<= k 2) (= a b)) (=> (>= k 3) (< a b))
       (<= r_plausible_lo a r_plausible_hi) (<= r_plausible_lo b r_plausible_hi)))

(define-fun in_region ((k Int) (a Real) (b Real) (x Real)) Bool
  (ite (= k 1) (>= x a)
  (ite (= k 2) (<= x a)
  (ite (= k 3) (and (<= a x) (<= x b))
               (or (< x a) (> x b))))))

;; the whole interval lies inside the region
(define-fun ci_inside ((k Int) (a Real) (b Real) (lo Real) (hi Real)) Bool
  (ite (= k 1) (>= lo a)
  (ite (= k 2) (<= hi a)
  (ite (= k 3) (and (<= a lo) (<= hi b))
               (or (< hi a) (> lo b))))))

;; the whole interval lies outside the region
(define-fun ci_disjoint ((k Int) (a Real) (b Real) (lo Real) (hi Real)) Bool
  (ite (= k 1) (< hi a)
  (ite (= k 2) (> lo a)
  (ite (= k 3) (or (< hi a) (> lo b))
               (and (<= a lo) (<= hi b))))))

(define-fun hyp_outcome_of ((k Int) (a Real) (b Real) (lo Real) (hi Real) (drift Bool)) HypOutcome
  (ite drift h_not_assessable
    (ite (ci_inside k a b lo hi) h_supported
      (ite (ci_disjoint k a b lo hi) h_contradicted h_inconclusive))))

;; ---- observation drift by outcome handling (v0.9) ---------------------------------------------
;; Codes from the question's outcome handling: basis 0 onset / 1 report; missing 0 exclude / 1 impute;
;; recent 0 trim / 1 nowcast. A diagnostic of the observation process can bias the estimand only if the
;; method does not correct for it: onset-date completeness matters when cases without an onset date are
;; left out of an onset-based count; the delay from onset to report matters whenever the method relies
;; on it (imputation, nowcast) or the outcome is counted by report date. The verdict's drift flag is the
;; disjunction of the diagnostics that matter. This is the only place the rule is defined;
;; skills/epi-protocol states it, skills/epi-model applies it, the model and report obligations check it.
(define-fun completeness_bias_uncorrected ((basis Int) (missing Int)) Bool (and (= basis 0) (= missing 0)))
(define-fun delay_bias_relevant ((basis Int) (missing Int) (recent Int)) Bool (or (= basis 1) (= missing 1) (= recent 1)))
(define-fun observation_drift_of ((basis Int) (missing Int) (recent Int) (completeness_drift Bool) (delay_drift Bool)) Bool
  (or (and (completeness_bias_uncorrected basis missing) completeness_drift)
      (and (delay_bias_relevant basis missing recent) delay_drift)))
