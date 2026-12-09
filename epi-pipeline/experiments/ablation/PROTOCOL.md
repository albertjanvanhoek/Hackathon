# Protocol: what does each guard component add? (ablation experiment, v0.4)

*Written 30 Nov 2026, before the first full run. Only a 3-fault plumbing test (`--faults=daily_reversed,lineage_broken,headline_flipped`) had been run when this was written; nothing below was changed after seeing the full results. Changes after that date are listed at the end with their reason.*

## Research question (PECO)

**Among** evaluation runs of the epi-pipeline on a fixed synthetic outbreak (`evals/cases/clean_growth`)
into which one defect from a fixed corpus has been injected, **how does** running the pipeline with a
guard component switched off (or with only one component on), **compared with** running it with every
component on, **change** the probability that the defect is stopped before a crate is published, the
probability that an undetected defect changes the published conclusion, and the time a run takes?

| Element | Definition |
|---|---|
| **P** (units) | One run = one (configuration, fault, replicate) triple on `evals/cases/clean_growth/spec.yaml`, in a fresh copy of the pipeline. Faults: the 27 defects in `faults.yaml` (classes: structure, data, computation, claim, question, metadata, provenance, tampering), each derived from an adversarial probe or added for coverage. Plus one control run (no fault) per configuration and replicate. |
| **E** (exposure) | A configuration: a subset of the switchable components in `architecture.yaml` (`contract_check`, `validator`, `z3`, `semantic`, `integrity`) disabled via `run_pipeline.R --eval --disable=…`. |
| **C** (comparator) | `all_on` (nothing disabled) for leave-one-out contrasts; `all_off` for single-component contrasts. |
| **O** (outcomes) | Primary: **detected** — the run does not complete (status `failed` or `integrity_failure`). Secondary: **caught_by** (the component named in the harness's stop message; `crash` if the stage itself errored), **caught late** (stopped at a later stage than the faulty one), **silent harm** (undetected and the published conclusion — verdict, headline, estimates, report body before *Provenance*, read from the crate — differs from the control run of the same configuration), **false alarm** (control run not completed), **seconds** per run and per component (from `log.jsonl`). |
| **Effect measures** | Difference in detection proportion vs the comparator, overall and per fault class; the set of faults *lost when removed* (detected in `all_on`, undetected without the component); the set *caught when alone*; mean seconds per run and per component on control runs. |
| **Time frame** | One run; no follow-up. |

## Designs

`run_ablation.R --design=`: `loo` (all on, each off, all off), `single` (all off, each alone),
`full` (both, 12 configurations), `factorial` (all 32 subsets, to estimate interactions). The first
analysis uses `full` with 1 replicate: the pipeline and faults are deterministic, so replicates only
measure timing noise.

## Expectations stated before the full run

1. With every component on, every fault in the corpus is detected and no control run raises an alarm.
2. With every component off, no fault is detected; faults with `touches_conclusion: true` mostly cause silent harm.
3. Validators and Z3 largely back each other up for data, computation and claim faults (few faults *lost when removed* for either).
4. Metadata and provenance faults in the crate's graph (`column_undefined`, `lineage_broken`, `validation_dropped`, `action_two_kinds`, `licence_not_iri`) are lost when `semantic` is removed.
5. Tampering faults are lost when `integrity` is removed.
6. `semantic` and `z3` each add a few seconds per run; contract checks and integrity checks are close to free.

## What the design cannot show

- The faults are injected by us, so the corpus reflects defects we thought of. *Natural* defects need
  agent-mode runs, where an LLM writes or edits stage scripts (planned). Detection rates are rates over
  this corpus, not over defects in the wild.
- A deterministic pipeline and fixed corpus give exact counts, not sampling uncertainty. Uncertainty
  becomes relevant with natural defects and with multiple base cases.
- Money (LLM tokens) and human review time are zero in scripted evaluation runs; they enter with agent
  mode and real checkpoints.
- `caught_by` is the first component that stopped the run. Components later in the gate may also have
  caught the fault; the leave-one-out and single designs measure that.

## Changes after the first full run

The first full run (`results/v0.4-full-first/`, 30 Nov 2026) exposed two measurement errors in the runner,
not in the pipeline. Both were corrected before the analysed run (`results/v0.4-full/`); the corpus,
designs and outcomes are otherwise unchanged.

1. **Inapplicable faults counted as misses.** `action_two_kinds` edits the Z3 action of a stage and
   `validation_dropped` removes a validation action; with Z3 or the validator disabled those actions do not
   exist, so the injection was a no-op and the run was counted as *undetected*. Faults now declare
   `requires:` and are reported as *not applicable* (excluded from denominators) in such configurations.
2. **Silent harm missed text appended to the report.** The conclusion signature stopped reading
   `report.md` at the *Provenance* section, so text appended at the end (`R_invented_in_text`,
   `outbreak_claim`, `crate_file_tampered`) could not count as a changed conclusion. The signature now
   reads the whole report and drops only the lines that differ between any two runs (run id, hashes,
   code digest, commit). Each run's signature hash is stored (`conclusion_md5`).

Also corrected: the corpus has 27 faults, not 26.
