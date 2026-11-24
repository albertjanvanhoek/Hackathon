# epi-pipeline v0 — an end-to-end, agent-ready outbreak analysis skeleton

A deliberately thin pipeline that runs from a raw linelist to a validated report,
built from SKILL.md files with deterministic R scripts. The point is not that each
stage is sophisticated yet; the point is that the whole chain works, every step is
checked, and every improvement can be measured.

```
spec ─► clean ─► analyse ─► model ─► visualise ─► report
          │         │          │          │          │
       validate  validate   validate   validate   validate
          │                    │
     [checkpoint]         [checkpoint]      ◄── human approval
```

## Quick start

Requirements: R ≥ 4.1 with `yaml`, `jsonlite`, `ggplot2`; pandoc optional (HTML report).

```bash
cd epi-pipeline
Rscript evals/simulate.R                                   # synthetic data with known truth
Rscript run_pipeline.R specs/example_outbreak.yaml         # pauses at the 'clean' checkpoint
Rscript run_pipeline.R specs/example_outbreak.yaml --approve=clean,model
Rscript evals/score.R --label="baseline"                   # scoreboard against the truth
```

The run folder `outputs/<id>_<timestamp>/` holds every stage output, the validator
results, `log.jsonl` and `05_report/report.md|html`.

## Design principles

1. **The deliverable is a reproducible run, not an answer.** Spec, outputs, checksums and
   log are kept together so an epidemiologist can review and rerun.
2. **Spec first.** One YAML file states the question, column mapping, reference lists and
   model assumptions. The agent writes it after inspecting the data; a human confirms it.
3. **Scripts compute, the agent decides.** Each SKILL.md tells an agent when and how to
   use its script and which judgement calls are its job. Heavy lifting is deterministic
   R, so the skills work with any model or agent harness, including local models.
4. **Builder and validator are separate.** Every stage has a `validate.R` that checks the
   contract (columns, conservation of counts, plausible ranges, figures match data,
   no row-level data in the report). A failing validator stops the run.
5. **Guardrails are deterministic.** Raw data is checksummed before and after each run;
   `guardrails/protect_raw_data.py` is a hook that blocks agent writes to raw data,
   truth files, validators and contracts.
6. **Autonomy is earned with evidence.** Checkpoints in the spec pause for human review.
   Remove a checkpoint only when the scoreboard shows that stage is reliable.
7. **Ratchet.** `evals/score.R` exits with status 1 when a previously passing criterion
   fails, so improvements cannot silently break something else.

## Layout

| Path | What |
|---|---|
| `specs/` | analysis specs (`example_outbreak.yaml` is the template) |
| `CONTRACTS.md` | inputs and outputs of each stage — the interface teams build against |
| `run_pipeline.R` | runner: stages, validators, checkpoints, checksum, log |
| `skills/epi-pipeline/` | orchestrator skill: how an agent runs and improves the pipeline |
| `skills/epi-{clean,analyse,model,visualise,report}/` | `SKILL.md` + `scripts/run.R` + `scripts/validate.R` |
| `evals/simulate.R` | synthetic outbreaks with known growth rate and planted data errors |
| `evals/score.R` | runs all cases, writes `scoreboard.md`, checks for regressions |
| `guardrails/` | hook that protects raw data, truth, validators and contracts |

## Evaluation set

`evals/simulate.R` creates four cases (clean growth, messy growth, overdispersed slow
growth, decline) with: mixed date formats, missing and year-typo onset dates, sex-code
variants, district case variants and misspellings, ages as text and invalid ages,
duplicates with cosmetic differences, and right truncation from a reporting delay.
`truth.json` and `truth_linelist.csv` hold what the pipeline should recover.

Baseline scoreboard (v0): **37/40 criteria**. All cleaning criteria pass on all cases;
the growth-rate criteria fail on `messy_growth` (r estimated 0.105 vs true 0.090, CI
0.092–0.118). A check over 300 replicate simulations gives mean r 0.089 and 96% CI
coverage, so this is chance in a single draw, not a bias — which points straight at the
first improvement below.

## Improvement backlog (good hackathon tasks)

- **Evals:** score model criteria over many seeds per case (coverage, bias) instead of one draw.
- **Evals:** harder planted errors — ambiguous day/month dates, ids that are not unique per
  case, free-text districts, non-UTF-8 files, extra/missing columns.
- **Profile step:** a skill that inspects an unknown raw file and drafts the spec
  (column mapping, date formats, reference lists) for human confirmation.
- **Model:** time-varying R(t) with `EpiEstim`; delays and nowcasting with `EpiNow2`.
- **Clean:** swap internals for `cleanepi` / `linelist` keeping the contract.
- **Analyse/visualise:** stratified epicurves (district, age), maps.
- **Data types:** aggregated counts instead of linelists; survey data.
- **Report:** Quarto template, decision-maker summary, translations.
- **Portability:** run the orchestrator skill in different agent harnesses and with local
  models; record which ones pass the scoreboard.

## How a team can split the work

One owner per stage, all building against `CONTRACTS.md`. Every change goes through
`Rscript evals/score.R --label="..."`; a regression blocks the merge. Contract changes
are agreed by the whole team.
