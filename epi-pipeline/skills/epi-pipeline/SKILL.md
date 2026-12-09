---
name: epi-pipeline
description: Run an end-to-end outbreak analysis (formal PECO question, clean, analyse, model, visualise, report, RO-Crate package) on a linelist in R through a harness that validates every stage, discharges Z3 proof obligations after every stage, pauses for human approval and records provenance. Use when asked to analyse outbreak or surveillance case data, estimate growth rate or R, or improve the pipeline against its evaluation set.
role: orchestrator
---

# Epi pipeline (orchestrator)

You coordinate seven stage skills (`epi-protocol`, `epi-clean`, `epi-analyse`, `epi-model`,
`epi-visualise`, `epi-report`, `fair-package`) through the harness `run_pipeline.R`. The scripts
compute and Z3 proves; you prepare the spec, interpret harness statuses, explain checkpoints to
the human and improve stages. The deliverable is a run folder (manifest, input snapshot, stage
outputs, validations, Z3 results, log, report) ending in an RO-Crate (`06_package/crate/`),
never an answer you wrote yourself.

Work from the `epi-pipeline/` folder. Read `framework/TOOL_POLICY.md` once per session:
it lists the commands you may run and the ones that are human-only. Z3 must be on the PATH
(`z3 --version`); without it every run stops at preflight with exit 4 and "z3 not found" —
tell the human, do not try to work around it. Stage-by-stage, what Z3 proves is listed under
`## Formal obligations` in each stage skill; `docs/ARCHITECTURE.md` gives the overview.

## Mode 1: analyse a dataset

1. **Inspect, read-only.** Header and ~20 rows of the raw file. Never write to `data/raw/`.
2. **Draft the spec** from `specs/example_outbreak.yaml` into `specs/<analysis_id>.yaml`:
   column mapping, date formats seen, reference lists, cutoff date, generation interval
   for this pathogen **with its literature source**, and
   - `question:` the PECO research question as precisely as the request allows: the population
     (which districts, sexes, ages; `all` only when the request means everyone), the plain-language
     descriptions of P, E, C and O, and a one-sentence `text`. Do not restrict the population to
     what looks interesting in the data: the question comes from the request.
   - `question.outcome`: how messy dates are handled (v0.9; docs/ARCHITECTURE.md §12), from the
     request and a look at the raw file, never from results: `missing_onset: impute` when many cases
     lack an onset date but have a report date; `recent_days: nowcast` when the most recent trend
     matters and delays are long (then set `model.right_truncation_days` to about 2);
     `date_basis: report` when onset dates are absent or unusable. Say what each assumes.
   - `fair:` title, description, keywords; licence, creators and `row_level_data` are proposed by
     you and **decided by the human** (default `reference_only` for real surveillance data).
   Show it to the human; run only after confirmation.
3. **Run:** `Rscript run_pipeline.R specs/<id>.yaml`. The harness checks the spec (schema, then
   Z3 preflight) first. It prints `Follow the run: <run_dir>/dashboard.html`: give the human that
   path straight away. The page shows the question, which stage and check is running, every result
   and failure reason, and your own tool calls (recorded by the guardrail hook, blocked ones in red);
   `outputs/index.html` lists all runs. It only observes: never treat it as an approval or edit it.
4. **Act on the exit status:**

| Exit | Status | What you do |
|---|---|---|
| 0 | completed | present the report (step 6) |
| 2 | paused | read `<run_dir>/CHECKPOINT.md` and the files it lists; summarise for the human. At `protocol`: the question as it will be answered (PECO table, time frame, effect measure, decision rule) — it is locked after approval. At `clean`: counts, largest flag categories. At `model`: estimates and the completeness diagnostic. Ask the human to approve, either with the Approve button in the dashboard (it asks for the PIN they chose in their own terminal) or in their own terminal with the command shown. **You never run `approve.R`, never type an approval PIN and never press Approve.** After they confirm, run `--resume <run_dir>`. |
| 1 | failed | read the `details` in `run_status.json`, the stage's `validation.json` and, if the message says "formal verification", `formal/<stage>.json` (which obligation, expected vs got; the SMT-LIB file is `formal/<stage>.smt2`). Fix the cause in the **spec**, or report that the stage cannot handle this data. Never edit validators, theories, outputs or the run folder. Start a new run. |
| 3 | integrity_failure | stop. Something changed inputs, code or validated outputs during the run. Report it to the human; do not retry until they have looked. |
| 4 | invalid spec / usage | fix the spec as the error message says. "formal preflight" errors name the Z3 obligation that failed (for example `age_bands_cover_range`). |

5. **Resume refuses** if anything changed after the checkpoint (data, spec, code, outputs).
   That is intended: start a new run and have it reviewed again.
6. **Present** the key finding exactly as in `05_report/results.json` (`headline`,
   `interpretation`), then the caveats. State the estimand. Do not upgrade "recorded cases
   with a known onset date are increasing" to "the outbreak is growing". If the verdict is
   `uncertain_observation`, say that the trend may reflect reporting, not transmission.
7. **Package:** point the human to `06_package/crate/` (RO-Crate 1.2: dataset, data dictionary,
   materials, metadata, Z3 formalisation; `ro-crate-preview.html` to browse it,
   `sh formal/verify.sh` to re-check the proofs). Depositing or sharing it is their decision.

## Mode 2: improve the pipeline

1. `Rscript framework/lint_skills.R`, `Rscript framework/check_requirements.R`,
   `Rscript tests/run_adversarial.R`, `Rscript evals/score.R`.
2. Pick **one** failing criterion, probe or obligation. Change only that stage's `run.R` (and its
   `SKILL.md`), on a branch. Keep the contract in `contracts.yaml`. A failing Z3 obligation means
   the stage's output breaks a stated guarantee: fix the stage, never the theory.
3. Rerun all four commands. `evals/score.R` exits 1 if a criterion that passes in the
   accepted baseline now fails, if a required case or criterion is missing, or if any
   pipeline run fails. Fix that before anything else.
4. If you need a validator, contract, dictionary, theory or test change, propose it to the
   human; you cannot make it.
5. New kind of data problem found? Propose a planted error for `evals/simulate.R` and a
   probe for `tests/adversarial/probes.R` so it is measured from now on.
6. Only a human promotes a new baseline (`evals/score.R --promote --by "Name"`).

## Mode 3: handle review notes from the dashboard

The human can also follow runs in the review dashboard (`Rscript dashboard/start.R`,
http://127.0.0.1:8787: runs with every guard step, the PECO question and hypothesis, Z3 and
OWL/SHACL results, evaluations, skills, the knowledge ledger) and leave notes on a run, a stage,
a check or a skill. Notes are files in `feedback/notes/`; read and answer them with
`dashboard/notes.R`. When asked to "handle the dashboard notes":

1. `Rscript dashboard/notes.R list`. For each note, `Rscript dashboard/notes.R start <id>`,
   then read what it points at: the run folder (`log.jsonl`, `run_status.json`, the stage's
   `validation.json`, `formal/<stage>.json`, `semantic/<stage>.json`, outputs and logs), the skill files.
2. Decide where the fix belongs, smallest first:
   - **the spec** (PECO question, column mapping, date formats, reference lists, cutoff, generation
     interval): change `specs/<id>.yaml` and start a new run. A request to draft a spec is Mode 1, step 1–2.
     A **hypothesis** is the human's: write it into the spec only in their words, before the data are
     seen; never derive one from the data or an earlier result of the same data (that is post hoc).
     A revision follows the ledger rules (`revises`, `accounts_for`; docs/ARCHITECTURE.md §11).
   - **a stage's `run.R` and its `SKILL.md`**: Mode 2, on a branch, one change at a time; rerun the
     Mode 2 commands and `evals/score.R --label="note <id>: …"`.
   - **validators, contracts, dictionary, theories, `framework/`, tests, evaluation truth, `knowledge/`**:
     you cannot change these; write a concrete proposal in the note's response and leave it `open`.
   - **the data itself** looks wrong: never edit `data/raw/`; say what you found.
3. Resolve each note: `Rscript dashboard/notes.R resolve <id> --status done --response "what
   changed, which evaluation result, which new run to look at" --files a,b`. Use `wontfix`
   with the reason when you disagree. Results are quoted from `results.json`, as in Mode 1.
4. Report in chat: per note one line (what changed, evaluation before → after, new run id).
   Changing any file under `skills/` or `framework/` invalidates runs that are paused at a
   checkpoint (the code digest changes); start a new run for the human to review.
