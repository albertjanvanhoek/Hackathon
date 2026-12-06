;; report.smt2 — obligations for stage 'report' (05_report).
;; Facts: report_facts(): the growth interval from 03_model/estimates.csv, the drift flag from
;; 03_model/model_report.json, the verdict from results.json and the claims made in report.md
;; (classified by literal phrases). ascertainment_stable is NOT a fact: it is free.

(declare-const ascertainment_stable Bool)
(define-fun v () Verdict (verdict_of r_lo r_hi drift))

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=verdict_entailed_by_evidence kind=instance
;; @desc The reported verdict is the one the decision rule gives for this interval and drift flag.
(push 1)
(echo "@obligation verdict_entailed_by_evidence")
(assert (not (and reported_verdict_known (= reported_verdict v))))
(check-sat)
(pop 1)

;; @obligation id=headline_makes_one_primary_claim kind=instance
;; @desc The key-finding line makes exactly one primary claim.
(push 1)
(echo "@obligation headline_makes_one_primary_claim")
(assert (not (and (or claim_increasing claim_decreasing claim_uncertain claim_reporting_artifact)
                  (not (and claim_increasing claim_decreasing)) (not (and claim_increasing claim_uncertain))
                  (not (and claim_increasing claim_reporting_artifact)) (not (and claim_decreasing claim_uncertain))
                  (not (and claim_decreasing claim_reporting_artifact)) (not (and claim_uncertain claim_reporting_artifact)))))
(check-sat)
(pop 1)

;; @obligation id=claims_licensed_by_verdict kind=instance
;; @desc Every claim in the report is licensed by the verdict, whatever is assumed about ascertainment.
(push 1)
(echo "@obligation claims_licensed_by_verdict")
(assert (not (and (=> claim_increasing (licensed_increasing v))
                  (=> claim_decreasing (licensed_decreasing v))
                  (=> claim_uncertain (licensed_uncertain v))
                  (=> claim_reporting_artifact (licensed_reporting_artifact v))
                  (=> claim_outbreak_growing (licensed_outbreak_growing v ascertainment_stable))
                  (=> claim_outbreak_declining (licensed_outbreak_declining v ascertainment_stable)))))
(check-sat)
(pop 1)

;; @obligation id=outbreak_claim_not_entailed kind=witness
;; @desc With this evidence, neither "the outbreak is growing" nor "... declining" is entailed.
(push 1)
(echo "@obligation outbreak_claim_not_entailed")
(assert (and (not (licensed_outbreak_growing v ascertainment_stable))
             (not (licensed_outbreak_declining v ascertainment_stable))))
(check-sat)
(pop 1)

;; @obligation id=hypothesis_outcome_entailed kind=instance
;; @desc The reported hypothesis outcome is the one the fixed rule gives for this interval and drift flag (h_none without a hypothesis).
(push 1)
(echo "@obligation hypothesis_outcome_entailed")
(assert (not (and reported_h_outcome_known
                  (=> has_hypothesis (= reported_h_outcome (hyp_outcome_of h_kind h_a h_b r_lo r_hi drift)))
                  (=> (not has_hypothesis) (= reported_h_outcome h_none)))))
(check-sat)
(pop 1)
