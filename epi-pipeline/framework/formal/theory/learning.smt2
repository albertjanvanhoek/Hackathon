;; learning.smt2 — obligations for the hypothesis and its history (v0.8), checked before a run starts.
;; Facts: learning_facts(): the spec's hypothesis (input/spec.yaml) and the knowledge ledger as it stood
;; when the run started (input/ledger.jsonl, a read-only snapshot): one entry per completed run that
;; assessed a hypothesis, with its interval, drift flag and outcome, hash-chained.
;;
;; The rules make learning from data explicit: a hypothesis keeps its version while it is re-tested;
;; a new version must revise the one before it, cite every earlier assessable run of its lineage,
;; be compatible with each of them (none of their intervals may contradict it), say something
;; different from its parent, and stay falsifiable. Nothing in the ledger is ever removed.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=ledger_chain_intact kind=instance
;; @desc Every ledger entry links to the hash of the entry before it and its own hash matches its content.
(push 1)
(echo "@obligation ledger_chain_intact")
(assert (not ledger_chain_valid))
(check-sat)
(pop 1)

;; @obligation id=version_in_sequence kind=instance
;; @desc A new hypothesis starts at version 1; a known one is re-tested unchanged at its latest version or revised as the next version.
(push 1)
(echo "@obligation version_in_sequence")
(assert (not (=> has_hypothesis
  (and (=> (not id_in_ledger) (and (= h_version 1) (not h_is_revision)))
       (=> id_in_ledger
           (or (and (= h_version ledger_max_version) (not h_is_revision) same_version_region_equal)
               (and (= h_version (+ ledger_max_version 1)) h_is_revision (= revises_version ledger_max_version) parent_known)))))))
(check-sat)
(pop 1)

;; @obligation id=revision_cites_all_evidence kind=instance
;; @desc A revision cites only runs of its own lineage, and every earlier assessable run of that lineage.
(push 1)
(echo "@obligation revision_cites_all_evidence")
(assert (not (=> h_is_revision
  (and citations_resolved
       (forall ((i Int)) (=> (and (<= 0 i) (< i ev_n) (ev_lineage i) (not (ev_drift i))) (ev_cited i)))))))
(check-sat)
(pop 1)

;; @obligation id=revision_accounts_for_evidence kind=instance
;; @desc No interval of a cited run contradicts the revised hypothesis.
(push 1)
(echo "@obligation revision_accounts_for_evidence")
(assert (not (=> h_is_revision
  (forall ((i Int)) (=> (and (<= 0 i) (< i ev_n) (ev_cited i) (not (ev_drift i)))
                        (not (= (hyp_outcome_of h_kind h_a h_b (ev_lo i) (ev_hi i) false) h_contradicted)))))))
(check-sat)
(pop 1)

;; @obligation id=revision_changes_claim kind=instance
;; @desc A revision states a different region from the version it revises.
(push 1)
(echo "@obligation revision_changes_claim")
(assert (not (=> (and h_is_revision parent_known) (not (and (= h_kind p_kind) (= h_a p_a) (= h_b p_b))))))
(check-sat)
(pop 1)

;; @obligation id=revision_stays_falsifiable kind=witness
;; @desc A stated (or revised) hypothesis still leaves plausible values of r that would contradict it.
(push 1)
(echo "@obligation revision_stays_falsifiable")
(declare-const lx Real) (declare-const ly Real)
(assert (=> has_hypothesis (and (region_well_formed h_kind h_a h_b)
                                (<= r_plausible_lo lx r_plausible_hi) (<= r_plausible_lo ly r_plausible_hi)
                                (in_region h_kind h_a h_b lx) (not (in_region h_kind h_a h_b ly)))))
(check-sat)
(pop 1)
