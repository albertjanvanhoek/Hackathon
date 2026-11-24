---
name: epi-pipeline
description: Run an end-to-end outbreak analysis (clean, analyse, model, visualise, report) on a linelist in R through a harness that validates every stage, pauses for human approval and records provenance. Use when asked to analyse outbreak or surveillance case data, estimate growth rate or R, or improve the pipeline against its evaluation set.
role: orchestrator
---

# Epi pipeline (orchestrator)

You coordinate five stage skills through the harness `run_pipeline.R`. The scripts compute;
you prepare the spec, interpret harness statuses, explain checkpoints to the human and
improve stages. The deliverable is a run folder (manifest, input snapshot, stage outputs,
validations, log, report), never an answer you wrote yourself.

Work from the `epi-pipeline/` folder. Read `framework/TOOL_POLICY.md` once per session:
it lists the commands you may run and the ones that are human-only.

## Mode 1: analyse a dataset

1. **Inspect, read-only.** Header and ~20 rows of the raw file. Never write to `data/raw/`.
2. **Draft the spec** from `specs/example_outbreak.yaml` into `specs/<analysis_id>.yaml`:
   column mapping, date formats seen, reference lists, cutoff date, generation interval
   for this pathogen **with its literature source**. Show it to the human; run only after confirmation.
3. **Run:** `Rscript run_pipeline.R specs/<id>.yaml`. The harness checks the spec first.
4. **Act on the exit status:**

| Exit | Status | What you do |
|---|---|---|
| 0 | completed | present the report (step 6) |
| 2 | paused | read `<run_dir>/CHECKPOINT.md` and the files it lists; summarise for the human (counts, largest flag categories, the completeness diagnostic, anything surprising). Ask the human to approve in their own terminal with the command shown. **You never run `approve.R`.** After they confirm, run `--resume <run_dir>`. |
| 1 | failed | read the `details` in `run_status.json` and the stage's `validation.json`. Fix the cause in the **spec**, or report that the stage cannot handle this data. Never edit validators, outputs or the run folder. Start a new run. |
| 3 | integrity_failure | stop. Something changed inputs, code or validated outputs during the run. Report it to the human; do not retry until they have looked. |
| 4 | invalid spec / usage | fix the spec as the error message says. |

5. **Resume refuses** if anything changed after the checkpoint (data, spec, code, outputs).
   That is intended: start a new run and have it reviewed again.
6. **Present** the key finding exactly as in `05_report/results.json` (`headline`,
   `interpretation`), then the caveats. State the estimand. Do not upgrade "recorded cases
   with a known onset date are increasing" to "the outbreak is growing". If the verdict is
   `uncertain_observation`, say that the trend may reflect reporting, not transmission.

## Mode 2: improve the pipeline

1. `Rscript framework/lint_skills.R`, `Rscript tests/run_adversarial.R`, `Rscript evals/score.R`.
2. Pick **one** failing criterion or probe. Change only that stage's `run.R` (and its
   `SKILL.md`), on a branch. Keep the contract in `contracts.yaml`.
3. Rerun all three commands. `evals/score.R` exits 1 if a criterion that passes in the
   accepted baseline now fails, if a required case or criterion is missing, or if any
   pipeline run fails. Fix that before anything else.
4. If you need a validator, contract or test change, propose it to the human; you cannot make it.
5. New kind of data problem found? Propose a planted error for `evals/simulate.R` and a
   probe for `tests/adversarial/probes.R` so it is measured from now on.
6. Only a human promotes a new baseline (`evals/score.R --promote --by "Name"`).
