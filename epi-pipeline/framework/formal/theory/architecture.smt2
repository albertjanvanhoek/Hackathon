;; architecture.smt2 — the architecture model (architecture.yaml) is well formed and agrees with the code.
;; Facts: architecture_facts() in framework/formal/facts.R (architecture.yaml, requirements.yaml, the
;; toggles the harness supports in framework/lib.R), run by framework/check_architecture.R.

;; @obligation id=facts_consistent kind=consistency
;; @desc The extracted facts are satisfiable (vacuity guard).
(push 1)
(echo "@obligation facts_consistent")
(check-sat)
(pop 1)

;; @obligation id=components_nonvacuous kind=witness
;; @desc The model has at least one active component with a toggle (otherwise the experiment has nothing to switch).
(push 1)
(echo "@obligation components_nonvacuous")
(assert (exists ((c String)) (and (active c) (has_toggle c))))
(check-sat)
(pop 1)

;; @obligation id=active_components_guarantee_requirements kind=instance
;; @desc Every active component guarantees at least one requirement, and every requirement it names exists in requirements.yaml.
(push 1)
(echo "@obligation active_components_guarantee_requirements")
(assert (not (and (forall ((c String)) (=> (active c) (exists ((r String)) (guarantees c r))))
                  (forall ((c String) (r String)) (=> (guarantees c r) (req r))))))
(check-sat)
(pop 1)

;; @obligation id=active_components_implemented kind=instance
;; @desc Every active component names its implementing files and all of them exist.
(push 1)
(echo "@obligation active_components_implemented")
(assert (not (forall ((c String)) (=> (active c) (implemented c)))))
(check-sat)
(pop 1)

;; @obligation id=toggles_match_harness kind=instance
;; @desc The toggles in the model are exactly the components the harness can switch off (framework/lib.R: COMPONENT_TOGGLES), one component per toggle.
(push 1)
(echo "@obligation toggles_match_harness")
(assert (not (and (forall ((t String)) (= (model_toggle t) (harness_toggle t)))
                  (forall ((c String) (d String) (t String)) (=> (and (toggle_of c t) (toggle_of d t)) (= c d))))))
(check-sat)
(pop 1)

;; @obligation id=planned_components_inert kind=instance
;; @desc A planned component has no toggle: the experiment can only switch what exists.
(push 1)
(echo "@obligation planned_components_inert")
(assert (not (forall ((c String)) (=> (planned c) (not (has_toggle c))))))
(check-sat)
(pop 1)

;; @obligation id=stage_gate_well_formed kind=instance
;; @desc Every step of the stage gate is the stage run itself or an active component.
(push 1)
(echo "@obligation stage_gate_well_formed")
(assert (not (forall ((x String)) (=> (gate_step x) (or (= x "stage_run") (active x))))))
(check-sat)
(pop 1)

;; @obligation id=audits_only_switchable kind=instance
;; @desc A component audits only components that can be switched off, and every switchable guard is audited by another active component (its absence is checked against the recorded configuration).
(push 1)
(echo "@obligation audits_only_switchable")
(assert (not (and (forall ((a String) (b String)) (=> (audits a b) (and (active a) (has_toggle b) (not (= a b)))))
                  (forall ((b String)) (=> (and (has_toggle b) (or (= b "validator") (= b "z3") (= b "semantic")))
                                           (exists ((a String)) (audits a b)))))))
(check-sat)
(pop 1)
