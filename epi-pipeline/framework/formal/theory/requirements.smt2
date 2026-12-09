;; requirements.smt2 — traceability of the formalised request (requirements.yaml).
;; Facts: requirements_facts() in framework/formal/facts.R, run by framework/check_requirements.R.

;; The parts of the original request (26 Nov 2026) that requirements must cover.
(define-fun request_part ((g String)) Bool
  (or (= g "question") (= g "z3") (= g "fair") (= g "adapt") (= g "formalise_request") (= g "semantic") (= g "architecture") (= g "interface") (= g "authoring") (= g "learning") (= g "observation")))

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=every_request_part_covered kind=instance
;; @desc Every part of the request has at least one requirement.
(push 1)
(echo "@obligation every_request_part_covered")
(assert (not (forall ((g String)) (=> (request_part g) (exists ((r String)) (and (req r) (req_group r g)))))))
(check-sat)
(pop 1)

;; @obligation id=every_requirement_implemented kind=instance
;; @desc Every requirement names at least one implementing file and all of them exist.
(push 1)
(echo "@obligation every_requirement_implemented")
(assert (not (forall ((r String)) (=> (req r) (implemented r)))))
(check-sat)
(pop 1)

;; @obligation id=every_requirement_verified kind=instance
;; @desc Every requirement names at least one verification (check, obligation, probe, lint) and all of them exist.
(push 1)
(echo "@obligation every_requirement_verified")
(assert (not (forall ((r String)) (=> (req r) (verified r)))))
(check-sat)
(pop 1)
