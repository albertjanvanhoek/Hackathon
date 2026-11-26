;; peco.smt2 — the formal population predicate of the research question (no obligations).
;; Included after the spec facts (framework/formal/facts.R: spec_facts), which define the
;; parameters pop_districts_all, pop_district_listed, pop_sex_all, pop_sex_listed,
;; pop_age_all, pop_age_lo, pop_age_hi from spec.yaml -> question.population.
;;
;; P: a unique recorded case (deduplicated case id) notified by the cutoff is in the
;; population iff its district, sex and age satisfy the restrictions below. When an age
;; range is given, cases with unknown age are outside the population (explicit rule).

(define-fun pop_district ((d String)) Bool (or pop_districts_all (pop_district_listed d)))
(define-fun pop_sex ((s String)) Bool (or pop_sex_all (pop_sex_listed s)))
(define-fun pop_age ((age_known Bool) (a Real)) Bool
  (or pop_age_all (and age_known (<= pop_age_lo a) (<= a pop_age_hi))))
(define-fun in_population ((d String) (s String) (age_known Bool) (a Real)) Bool
  (and (pop_district d) (pop_sex s) (pop_age age_known a)))
