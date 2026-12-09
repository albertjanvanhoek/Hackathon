# Ablation experiment: what does each guard component add?

The pipeline stacks several independent guards after every stage (`architecture.yaml`):
a structural contract check, an independent validator, Z3 proof obligations, OWL/SHACL checks and
an integrity check. This experiment switches them on and off, injects known defects, and measures
what is caught, where, by which component, and at what cost — so the benefit of each component can
be stated formally instead of assumed.

| File | What |
|---|---|
| `PROTOCOL.md` | the pre-registered question (PECO), outcomes, designs, expectations and limits |
| `faults.yaml` | the fault corpus: 27 defects in 8 classes, each traced to an adversarial probe |
| `run_ablation.R` | runs configurations × faults (+ a control) in disposable copies of the pipeline |
| `report_ablation.R` | renders `report.md` from a result folder |
| `results/<label>/` | `results.csv` (one row per run), `results.json` (design, environment), `report.md` |

```bash
cd epi-pipeline
Rscript experiments/ablation/run_ablation.R --design=loo                      # 7 configurations, ~15 min on 2 cores
Rscript experiments/ablation/run_ablation.R --design=full --label=my-run      # 12 configurations
Rscript experiments/ablation/run_ablation.R --design=factorial --jobs=8       # all 32 subsets (interactions)
Rscript experiments/ablation/run_ablation.R --faults=lineage_broken,raw_changed --design=single
```

Switching a component off is only possible in evaluation runs (`run_pipeline.R --eval --disable=…`).
A disabled guard is *declared*, not silently missing: the manifest and the crate record the
configuration, and the components that audit others (package validator, Z3, SHACL) check against it.

**Outcomes per run**: detected (the run did not complete), the component that stopped it, whether it
was caught at a later stage than the fault, *silent harm* (undetected, and the published conclusion in
the crate differs from the control run), false alarms on the control, and seconds per run and per
component.

**Adding a component** (e.g. Lean, SPARQL competency questions, ODRL): implement it, give it a
`toggle` in `architecture.yaml` and `COMPONENT_TOGGLES` (Z3 proves the two agree), and re-run.
**Adding a fault**: add an entry to `faults.yaml` with its class, stage and injection.

**Agent mode (next)**: replace injected faults by natural ones — an LLM agent writes or edits stage
scripts under each configuration — and add tokens (money), retries and human review minutes to the
outcomes.

## First results (`results/v0.4-full/`, 30 Nov 2026)

Design `full` (12 configurations × 27 faults + control = 336 runs, 1 replicate, one base case).
Full tables: [`results/v0.4-full/report.md`](results/v0.4-full/report.md).

- **All components on:** 27/27 faults stopped, no false alarms; about 21 s per run.
- **All off:** 1/25 applicable faults stopped (by a stage crash), and **10 silently change the published
  conclusion** (verdict, estimates or report text).
- **Each component, leave-one-out** (faults no other guard catches):
  - validator: 3 (`figures_garbage`, `ledger_incomplete`, `R_invented_in_text`)
  - semantic: 4 (`outcome_unbound`, `variable_without_role`, `lineage_broken`, `action_two_kinds`)
  - integrity: 1 (`earlier_output_changed`)
  - Z3: none
  - contract check: none
- **Redundancy is where Z3 earns its place.** With validators off, Z3 still stops 14 of the 19 faults the
  validators normally catch first (OWL/SHACL stops 1 more; 3 are lost; 1 is not applicable). Alone, it catches 16 of 26, against 21 of 26 for validators and 7 of 25 for OWL/SHACL.
- **Cost per run** (all on): validators ≈3 s, Z3 ≈5 s, semantic ≈5 s; contract and integrity checks ≈0.

Read with the protocol's limits: the corpus was largely written as probes *against validators*, which
favours them; the faults are injected, not natural; one deterministic base case gives exact counts but
no sampling uncertainty. The factorial design and agent-mode runs are the next steps.
