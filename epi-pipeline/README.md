# epi-pipeline v0.1 — a framework for agent-run outbreak analysis

An end-to-end pipeline from a raw linelist to a report, built from SKILL.md files with
deterministic R scripts, driven by a harness that decides — independently of the stages —
whether a run is valid. v0.1 rebuilds the framework after an adversarial review
(24 Nov 2026) showed that v0 could pass every validator while producing wrong or
over-claimed results.

```
                 contracts.yaml (stages, outputs, required checks, spec schema)
                                   │
spec ─► preflight ─► clean ─► analyse ─► model ─► visualise ─► report ─► results.json ─► report.md
            │          │         │         │          │           │
            │      [contract check + independent validator + integrity check after every stage]
            │          │                   │
            │     checkpoint           checkpoint  ──►  human approves in a terminal (hash-bound)
            │                                            ──►  run_pipeline.R --resume <run_dir>
       manifest.json: input snapshot hashes, code digest, git commit, package versions
```

## The framework in five parts

| Part | Where | What it guarantees |
|---|---|---|
| **Skill standard** | `framework/SKILL_STANDARD.md`, `framework/skill_template/`, `framework/lint_skills.R` | every stage states its estimand and what it must *not* be used to claim; validators recompute from upstream data instead of trusting the stage; each skill lists failure probes. Lint enforces the mechanical parts. |
| **Contracts** | `contracts.yaml` | outputs with columns, required check ids, and a spec schema — enforced by the harness itself. |
| **Harness** | `run_pipeline.R`, `framework/lib.R` | spec preflight; read-only input snapshot; a stage passes only with exit 0 **and** a fresh, complete, passing `validation.json`; integrity of inputs, code and validated outputs checked after every stage and before every exit; unique run ids; manifest. |
| **Approvals** | `framework/approve.R` | human-only (terminal confirmation); bound to hashes of inputs, spec, code and reviewed outputs; `--resume` refuses on any mismatch. `--eval` (no checkpoints) is refused for real specs. |
| **Tool-use policy** | `framework/TOOL_POLICY.md`, `framework/guardrails/` | what agents may and may not run or edit; Claude Code permissions + hook example; an honest table of which layer prevents and which only detects. |

Measurement: `evals/` (scored synthetic cases, an accepted baseline that never moves by
itself, multi-seed calibration) and `tests/` (29 adversarial probes, one or more per
review finding).

## Quick start

R ≥ 4.1 with `yaml`, `jsonlite`, `ggplot2`; Python 3 for the hook; pandoc optional (HTML report).

```bash
cd epi-pipeline
Rscript framework/lint_skills.R                       # skills meet the standard
Rscript tests/run_adversarial.R                       # 29 probes, ~2 min
Rscript evals/score.R                                 # scoreboard vs accepted baseline
Rscript evals/calibration.R                           # bias / coverage over 200 seeds per scenario

Rscript run_pipeline.R specs/example_outbreak.yaml    # pauses after 'clean'
# human, in a terminal:
Rscript framework/approve.R outputs/<run_id> clean --by "Your Name"
Rscript run_pipeline.R --resume outputs/<run_id>      # pauses after 'model'; approve again, resume again
```

Exit codes: 0 completed · 1 failed · 2 paused · 3 integrity failure · 4 invalid spec.

## What the report may claim

The model's estimand is **growth of recorded cases with a known onset date**, not growth of
the outbreak. The verdict is derived by rule and downgraded when the data cannot support it:
if the share of cases with a known onset date changes over the fit window, the verdict is
`uncertain_observation` and the headline says the trend may reflect reporting. See
`skills/epi-report/SKILL.md`.

## Review findings and what changed

| Finding | Change | Probe(s) |
|---|---|---|
| F01 ratchet accepts broken runs | accepted `evals/baseline.json` (human promotion only), required set in `evals/expected.yaml`, failed runs always fail | `score_retry_broken`, `score_removed_case` |
| F02 approval not bound to artifacts | approval records with hashes; resume of the same run; terminal confirmation; `--eval` restricted | `approval_requires_terminal`, `resume_without_approval`, `resume_after_output_change`, `eval_mode_on_real_spec` |
| F03 exit code overrides verdict | harness checks `validation.json`: present, nonce, verdict, every required check | `validator_missing_json`, `validator_false_verdict`, `validator_stale_json` |
| F04 totals mistaken for correctness | validators recompute per date / week / record from upstream; harness checks output columns | `clean_drop_case`, `analyse_reverse_daily`, `analyse_reverse_weekly`, `contract_column_violation` |
| F05 negative halving-time bound | `duration_from_r()` handles every sign pattern; validator re-derives durations | `model_halving_crosses_zero` |
| F06 raw data protection incomplete | read-only snapshot; integrity at every exit; code changes detected; hook covers known bypasses (still a speed bump) | `raw_changed_during_stage`, `raw_changed_at_checkpoint`, `code_changed_during_run`, `hook_blocks_known_bypasses` |
| F07 completeness change shown as growth | estimand-scoped headline; completeness diagnostic; `uncertain_observation` verdict; drift scenario in evals and calibration | `completeness_drift_headline` |
| F08 invalid config accepted | spec preflight against `contracts.yaml`; unknown methods stop the model; R re-derived | `spec_invalid_method`, `spec_negative_gi_sd`, `model_fabricated_R` |
| F09 figures / report not checked | PNG header checks, plotted data files, report rendered from `results.json`, headline and numbers bound | `visualise_garbage_png`, `report_false_headline`, `report_extra_R` |
| F10 unsafe privacy regex | literal token comparison; numeric ids reported as not checkable | `report_numeric_case_id`, `report_regex_case_id` |
| F11 cleaning changes not logged | `ledger.csv` (every transformation) separate from `flags.csv` (decisions) | `clean_silent_normalisation` |
| F12 provenance incomplete | `manifest.json` (code digest + per-file hashes, git, packages, input snapshot); calibration script committed | — (source inspection) |

The reviewer's own probe scripts target the v0 interface (`--approve`, `--auto`, run
names) and no longer run unchanged; their constant-incidence dataset (T18) was rerun
through the new harness and now gives `uncertain_observation`.

## Not verified / known limits

- The hook matches text and can be bypassed; only OS-level read-only permissions *prevent*
  writes (see `framework/TOOL_POLICY.md`). Not set up here.
- The approver's name is not authenticated; terminal confirmation is a practical barrier.
- Case ascertainment stability cannot be tested with linelist data alone; it is stated as an assumption.
- No small-cell suppression in the report.
- Scoreboard criteria are single draws (`messy_growth` misses its true r by chance);
  calibration over 200 seeds shows ~93–94% interval coverage and negligible bias when completeness is stable.
- The completeness diagnostic fires falsely in ~4% of small, fast-growing outbreaks (few early cases).

## Layout

| Path | What |
|---|---|
| `contracts.yaml` | stage contracts and spec schema |
| `run_pipeline.R` | harness |
| `framework/` | lib, validator helper, approve, lint, skill standard and template, tool policy, guardrails |
| `skills/epi-pipeline/` | orchestrator skill for agents |
| `skills/epi-{clean,analyse,model,visualise,report}/` | `SKILL.md`, `scripts/run.R`, `scripts/validate.R` |
| `specs/` | analysis specs |
| `evals/` | `simulate.R`, `cases/`, `expected.yaml`, `score.R`, `calibration.R`, results |
| `tests/` | `run_adversarial.R`, `adversarial/probes.R` |
