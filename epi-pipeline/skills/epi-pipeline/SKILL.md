---
name: epi-pipeline
description: Run an end-to-end outbreak analysis (clean, analyse, model, visualise, report) on a linelist in R, with validators, human checkpoints and a provenance log. Use when asked to analyse outbreak or surveillance case data, estimate growth rate or R, or improve the pipeline against its evaluation set.
---

# Epi pipeline (orchestrator)

You coordinate five stage skills (`epi-clean`, `epi-analyse`, `epi-model`,
`epi-visualise`, `epi-report`). You do not do the analysis yourself in free-form
code: the deterministic scripts do the computing, you decide, check and explain.
The deliverable is a reproducible run folder (spec, outputs, log, report), not an answer in chat.

Work from the `epi-pipeline/` folder. Contracts between stages: `CONTRACTS.md`.

## Mode 1: analyse a dataset

1. **Inspect, never modify.** Read the header and ~20 rows of the raw file. Never
   edit, overwrite or move raw data; the runner checksums it and fails if it changes.
2. **Write the spec.** Copy `specs/example_outbreak.yaml` to `specs/<analysis_id>.yaml`
   and adapt: column mapping, date formats seen, district reference list, sex codes,
   cutoff date, generation interval for this pathogen (state its source).
   Show the spec to the human and get confirmation before running.
3. **Run:** `Rscript run_pipeline.R specs/<id>.yaml`
4. **At a checkpoint** (exit code 2) read `<run_dir>/CHECKPOINT.md` and the files it
   lists. Summarise for the human in a few lines: counts, largest flag categories,
   anything surprising. Only the human approves; then rerun with `--approve=<stages>`.
5. **On a failed validator** (exit code 1) read `<stage_dir>/validation.json`.
   Fix the cause in the **spec** (mapping, formats, reference lists) or report that the
   stage cannot handle this data yet. Never edit a validator to make it pass, never
   hand-edit outputs.
6. **Deliver** `05_report/report.md` (and `.html`) plus the run folder path. Repeat the
   key finding and the limitations; do not add claims that are not in the report.

## Mode 2: improve the pipeline

1. `Rscript evals/score.R --label="baseline"` and read `evals/scoreboard.md`.
2. Pick **one** failing cell. Find the cause in the responsible stage's `run.R`.
3. Change only that stage; keep its contract (`CONTRACTS.md`). Rerun the stage's
   validator on an example run, then `Rscript evals/score.R --label="<what changed>"`.
4. Exit code 1 means a regression: something that passed now fails. Revert or fix
   before anything else.
5. When you find a new kind of data problem in real data, add it to `evals/simulate.R`
   as a planted error first, so the scoreboard measures it.

## Never

- send row-level data outside the run folder or into the report
- skip a checkpoint because it is slow
- change `CONTRACTS.md` on your own; that is a team decision
