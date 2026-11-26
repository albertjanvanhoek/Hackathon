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
