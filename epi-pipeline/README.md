# epi-pipeline v0.9 — a framework for agent-run outbreak analysis

An end-to-end pipeline from a raw linelist to a report and a FAIR package, built from SKILL.md
files with deterministic R scripts, driven by a harness that decides — independently of the
stages — whether a run is valid. v0.1 rebuilt the framework after an adversarial review
(24 Nov 2026). **v0.2** (26 Nov 2026) adds a formal research question (PECO), Z3 proof
obligations from the spec to the published package, and an RO-Crate as the output of every run.
**v0.3** (30 Nov 2026) adds a semantic layer beside Z3: an OWL 2 RL ontology that reuses schema.org,
PROV-O and SKOS, a knowledge graph of every run, and SHACL shapes on the locked question and on the
published crate. Z3 checks the values; OWL/SHACL check the meaning and links of the metadata; each
layer verifies the other's results (see [§6 of the architecture](docs/ARCHITECTURE.md)).
**v0.4** (30 Nov 2026) makes the architecture itself data (`architecture.yaml`, proved consistent with
the harness by Z3) and adds an experiment that switches guard components on and off against a
classified fault corpus, measuring detection, silent harm, false alarms and time per component
([`experiments/ablation/`](experiments/ablation/README.md), [§7](docs/ARCHITECTURE.md)).
**v0.5** (1 Dec 2026) adds a live **run dashboard**: every run writes `dashboard.html` (self-contained,
works offline, refreshes itself while the run is going) showing the locked question, a stage × check
plate (stage script, contract, validator, Z3, OWL/SHACL, integrity), the reason for any stop, and the
agent's tool calls next to the pipeline's events; `outputs/index.html` lists all runs ([§8](docs/ARCHITECTURE.md)).
**v0.6** (5 Dec 2026) adds a **proof-checked Bend 2 core** of the decision logic (`framework/bend/`: the
verdict rule, claim licensing, ISO week start and age-range rule, with laws restating the Z3 theorems) and
an **author-time fault experiment** that applies the same eight mutations to the R scripts and to the core
([`experiments/authoring/`](experiments/authoring/README.md), [§9](docs/ARCHITECTURE.md)). Pilot result: the
run-time guards stopped a mutant only when an evaluation case reached its branch (9 of 30 runs with
law-breaking mutants); the Bend checker refused all six law-breaking mutants in about 0.2 s each.
**v0.7** (6 Dec 2026), after a methodological review: **strengthened laws** (`framework/bend/spec.bend`,
`LAWS_v2.bend`, `PROOF_v2.bend`: independent predicates, valid-interval domain, every claim tied to its
verdict, full age ranges, witnesses), a **specification-adequacy and testing-comparator experiment**
([`experiments/specification/`](experiments/specification/README.md)) and a draft **agent-study protocol**
([`experiments/agent/PROTOCOL.md`](experiments/agent/PROTOCOL.md)). Result: the v0.6 laws admitted 6 of 12
task-invalid variants; the v0.7 laws admitted none, and so did 29 targeted unit tests and seeded random tests.
**v0.8** (6 Dec 2026) adds a **formal hypothesis** and a **learning loop**. A spec may state, before the data,
a hypothesis about the growth rate as a region (`at_least`, `at_most`, `between`, `outside`); the report states
whether the observed interval supports, contradicts or is inconclusive about it, and Z3 proves that outcome.
Each completed run appends its outcome to a hash-chained ledger (`knowledge/ledger.jsonl`); a revised
hypothesis (version 2, 3, …) is admitted only if Z3 shows it cites and is compatible with every earlier run
of its lineage, changes the claim and can still be contradicted. `Rscript framework/learn.R status` writes the
current theory (`THEORY.md`, `theory.smt2`) ([§11](docs/ARCHITECTURE.md)).
**v0.9** (9 Dec 2026) prepares the pipeline for **messy observation processes**. The question's outcome can now
say, before the data, how dates are handled: `missing_onset: impute` imputes missing onset dates from the report
date (delays from cases with both dates reported nearby, same district when possible; M imputations with an
approximate Bayesian bootstrap, pooled with Rubin's rules); `recent_days: nowcast` corrects the most recent days
for reporting delay (truncation-corrected delay distribution as an offset) instead of dropping them;
`date_basis: report` counts by report date when onset dates are absent. The analyse stage reports how missingness
depends on district, sex, age and report week. One rule (`observation_drift_of`) decides which drift diagnostic
(onset completeness, delay to report) can bias the chosen method, and the verdict uses only those. Validators refit
and pool independently and Z3 checks conservation, the nowcast fractions and the drift rule. Defaults reproduce
v0.8 exactly. Three new evaluation cases and a calibration over seeds
([`evals/calibration_adjusted.md`](evals/calibration_adjusted.md)) ([§12](docs/ARCHITECTURE.md)).
Paper draft on the method (feasibility study): [`docs/PAPER.md`](docs/PAPER.md).
Design: [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md). The request, formalised and traced:
[`docs/REQUIREMENTS.md`](docs/REQUIREMENTS.md).

```
 contracts.yaml (stages, outputs, checks, obligations, spec schema)   dictionary.yaml   framework/formal/theory/*.smt2
                                   │
spec ─► preflight ─► protocol ─► clean ─► analyse ─► model ─► visualise ─► report ─► package ─► 06_package/crate/
 (PECO,  schema +     PECO +                                                          RO-Crate 1.2
  fair)  Z3 'spec'    data dictionary
            │            │         │         │         │          │          │         │
            │   [contract check + independent validator + Z3 obligations + integrity check after every stage]
            │            │         │                   │
            │       checkpoint  checkpoint        checkpoint  ──►  human approves in a terminal (hash-bound)
            │    (question locked                              ──►  run_pipeline.R --resume <run_dir>
            │     before any data)
       manifest.json: input snapshot hashes, code digest, git commit, package versions, solver version
```

## The framework in seven parts

| Part | Where | What it guarantees |
|---|---|---|
| **Skill standard** | `framework/SKILL_STANDARD.md`, `framework/skill_template/`, `framework/lint_skills.R` | every stage states its estimand and what it must *not* be used to claim; validators recompute from upstream data; every stage has formal obligations; each skill lists failure probes. Lint enforces the mechanical parts. |
| **Contracts and dictionary** | `contracts.yaml`, `dictionary.yaml` | outputs with columns, required check ids, required Z3 obligation ids, spec schema; a definition for every column — enforced by the harness and proved by Z3. |
| **Formal question** | spec `question:`, `skills/epi-protocol` | PECO with plain-language, operational and SMT-LIB layers, fixed before data processing and approved by a human. |
| **Z3 layer** | `framework/formal/` | SMT-LIB 2.6 obligations for every step, independent fact extraction, vacuity guard, self-contained re-runnable instances. |
| **Run dashboard** (v0.5) | `framework/dashboard.R`, `framework/dashboard_template.html` | live `dashboard.html` per run and `outputs/index.html`; the guardrail hook records the agent's tool calls (`outputs/agent_activity.jsonl`, targets only, never contents) so they appear in the activity feed. Observes only; `EPI_DASHBOARD=0` switches it off. |
| **Architecture model** (v0.4) | `architecture.yaml`, `framework/check_architecture.R` | every component, what it checks and guarantees, which can be switched off and who audits it; Z3 proves the model agrees with the harness. Evaluation runs can `--disable` components; a disabled guard is declared in the manifest and crate, and auditors check against it. |
| **Semantic layer** (v0.3) | `framework/semantic/` | OWL 2 RL ontology (`epi.ttl`), knowledge graph built from upstream sources (`kg.py`), SHACL shapes on the question (`protocol`) and the crate (`package`), consistency and non-vacuity guards; results bound like Z3's, and checked by Z3. |
| **Harness** | `run_pipeline.R`, `framework/lib.R` | spec preflight (schema + Z3); read-only input snapshot; a stage passes only with exit 0 **and** a fresh passing `validation.json` **and** a fresh `formal/<stage>.json` with every obligation discharged; integrity of inputs, code, validated outputs and formal results after every stage; unique run ids; manifest. |
| **Approvals** | `framework/approve.R`, `framework/approval.R` | human-only (terminal confirmation, or the dashboard's Approve button behind a PIN chosen in the terminal); bound to hashes of inputs, spec, code, reviewed outputs and their Z3 results; `--resume` refuses on any mismatch. `--eval` is refused for real specs. |
| **FAIR package** | `skills/fair-package` | RO-Crate 1.2 with dataset, data dictionary, research materials, provenance metadata and the Z3 formalisation; validated and formally verified like any stage. |

Plus the tool-use policy (`framework/TOOL_POLICY.md`, `framework/guardrails/`). Measurement:
`evals/` (scored synthetic cases, an accepted baseline that never moves by itself, multi-seed
calibration), `tests/` (69 adversarial probes), `experiments/ablation/` (what each component adds) and `framework/check_requirements.R`.

## Quick start

R ≥ 4.1 with `yaml`, `jsonlite`, `ggplot2`, `digest`; **Z3** on the PATH (`apt install z3`, `brew install z3`
or `pip install z3-solver`; tested with 4.8.12); Python 3 with `rdflib`, `pyshacl`, `owlrl`, `pyyaml`
for the semantic layer and the hook (`pip install rdflib pyshacl owlrl pyyaml`; tested with rdflib 7.6,
pySHACL 0.40); `sha256sum` or `shasum`;
pandoc optional (HTML report).

```bash
cd epi-pipeline
Rscript framework/lint_skills.R                       # skills and formal theories meet the standard
Rscript framework/check_requirements.R                # Z3: every requirement implemented and verified
Rscript framework/check_architecture.R                # Z3: the architecture model agrees with the harness
Rscript tests/run_adversarial.R                       # 69 probes
Rscript framework/dashboard.R --latest                # (re)render the dashboard of the latest run; --index for all runs
Rscript experiments/ablation/run_ablation.R --design=loo   # switch components off, inject faults, measure
BEND_MAIN=<bend checkout>/bend2/main.ts Rscript experiments/authoring/run_authoring.R   # author-time faults: Bend core vs run-time guards
Rscript evals/score.R                                 # scoreboard vs accepted baseline
Rscript evals/calibration.R                           # bias / coverage over 200 seeds per scenario

Rscript run_pipeline.R specs/example_outbreak.yaml    # pauses after 'protocol' (the question)
# human, in a terminal:
Rscript framework/approve.R outputs/<run_id> protocol --by "Your Name"
Rscript run_pipeline.R --resume outputs/<run_id>      # pauses after 'clean'; approve, resume; pauses after 'model'; approve, resume
# result: outputs/<run_id>/05_report/report.md and the RO-Crate outputs/<run_id>/06_package/crate/
sh outputs/<run_id>/06_package/crate/formal/verify.sh # anyone can re-check the Z3 results from the crate
sh outputs/<run_id>/06_package/crate/semantic/verify.sh   # ... and the OWL/SHACL results
```

Exit codes: 0 completed · 1 failed (stage, validator, Z3 or SHACL) · 2 paused · 3 integrity failure · 4 invalid spec (schema or Z3 preflight).

## Review dashboard and the improvement loop

Beside the per-run `dashboard.html` (v0.5, observe only), an interactive review dashboard:

```bash
Rscript dashboard/start.R          # http://127.0.0.1:8787  (needs shiny, bslib, DT, commonmark, processx)
```

At start it asks, in your terminal, for an **approval PIN** for this session. With it, each checkpoint
has an *Approve* button: you give your name, an optional note and the PIN, and the run continues by
itself. The PIN is kept only as a salted hash in the dashboard's memory (`framework/approval.R`) and
five wrong tries lock the button until a restart. Press Enter instead to approve only with
`framework/approve.R`. Both routes write the same hash-bound approval record.

The question conversation runs the Claude Code program headless (`claude -p`, found on PATH or where the
Claude desktop app installs it; `EPI_CLAUDE` overrides). Sign it in once with `claude auth login`.
`EPI_INTERVIEW_ENGINE=mock` swaps in a scripted stand-in for testing. Conversations are kept in
`specs/dialogues/` (not committed: they can quote anything you typed).

**Analysis** is one path in five steps. A progress bar shows where an analysis is, and a *What's next*
line names the one thing that is yours to do. Each checkpoint belongs to the step it concludes.

| Step | What happens there |
|---|---|
| **1 Question** | a conversation with Claude (no tools, no data; `skills/epi-protocol/interview.md`) that pins down the PECO question and your hypothesis (optional, stated before the data) one question at a time, with a live protocol card, and ends with a plain-language read-back you confirm; that writes the spec. The *protocol* approval after the first stage shows the read-back next to the run's question |
| **2 Data** | upload a linelist to `data/raw/` (read-only, not committed), match its columns, check the spec against `contracts.yaml`, start the run; then the cleaning report, flags and ledger. Ends with the *clean* approval |
| **3 Run** | the remaining stages, each with its guard steps (script, contract, validator, Z3, OWL/SHACL), outputs, checks and logs; all proofs; `log.jsonl` and provenance. The *model* approval is the last stop |
| **4 Results** | the finding, the estimates, the hypothesis outcome, the figures, the report and the RO-Crate |
| **5 Learn** | what the run adds: the knowledge ledger, the current theory, notes on the run, and a new analysis based on this one |

**Workshop** (menu) is for improving the pipeline: **Evaluate** (lint, Z3 requirement and architecture
checks, adversarial probes, scored evaluation cases, scoreboard, history, calibration, baseline),
**Skills** (each stage's `SKILL.md`, `run.R`, `validate.R`, changes and history), **Knowledge** and
**Notes** (review notes on runs, stages, checks or skills, with the agent's answers).

The loop: run → review → leave notes → ask the agent to *handle the dashboard notes*
(orchestrator skill, Mode 3) → check the new run and the evaluation history → mark notes done →
a human promotes the baseline and merges. Approvals (PIN or terminal) and baseline promotion stay human-only.

**Windows:** R need not be on PATH; `framework/lib.R` adds R, winget's Z3 and Git's `sha256sum`, uses
`python` where `python3` is only the Microsoft Store stub, passes environment variables without
`system2(env=)`, and takes approvals from the console only when standard input is a console.

## The formal research question (PECO)

The spec's `question:` block defines population (unique recorded cases notified by the cutoff,
restricted by `districts`, `sex`, `age_years`), exposure and comparator (onset on day t+1 vs t
within the time frame), outcome (population cases with a known onset date per day; since v0.9
optionally with missing onsets imputed, recent days nowcast, or counted by report date), effect
measure (`log_incidence_rate_ratio_per_day` = r) and confidence level. The `protocol` stage
resolves it — from the spec alone — into `00_protocol/question.json` (operational definitions,
time frame, derived quantities, handling of missing onset dates, the fixed decision rule,
licensed and unlicensed claims, assumptions), `protocol.md` and the data dictionary, and the
run pauses for a human to lock the question. The population restriction is applied in
`analyse`, and Z3 proves that every count equals the formal predicate `in_population`
(`framework/formal/theory/peco.smt2`) evaluated over the cleaned records.

## Z3 from start to finish

Every step has proof obligations in `framework/formal/theory/<step>.smt2`; `framework/formal/prove.R`
extracts facts from the run (protected code, upstream sources), writes a self-contained
`formal/<step>.smt2`, runs Z3 and records `formal/<step>.{out,json}`. Kinds: `consistency` and
`witness` expect `sat`, `theorem` and `instance` expect `unsat` (negation asserted); every set
opens with the vacuity guard `facts_consistent`.

| Step | Obligations | Examples |
|---|---|---|
| spec (preflight) | 10 | fit window outside the truncated days; age bands cover [0, age_max]; population lists drawn from the reference lists; population non-vacuous |
| protocol | 13 (5 theorems) | the decision rule is a partition; each verdict licenses one claim; outbreak claims need an untestable assumption; duration and R lemmas; question.json = spec; dictionary = contract |
| clean | 6 | raw rows reconciled from the raw file and the ledger; values in their dictionary domains |
| analyse | 6 | counts = population predicate over the records, per day and per report week; weekly = sum of daily |
| model | 9 | interval ordering; doubling/halving vs sign; log 2/abs(r) at the matching bounds; R on the side of 1; window as specified |
| visualise | 4 | plotted = weekly incidence; incomplete weeks marked exactly |
| report | 5 | verdict entailed by the evidence; every claim licensed; outbreak claim not entailed |
| package | 10 | every file described and checksummed; every column in the dictionary; formal and semantic results included and passed; row-level policy; provenance per stage |

Each `formal_*` probe neutralises the stage validator and shows that Z3 alone rejects the error.

## OWL + SHACL beside Z3 (v0.3)

After Z3, the harness runs `framework/semantic/check.py` for stages whose contract lists `semantic:`
checks. It builds the run's knowledge graph, closes it under OWL 2 RL with `epi.ttl`, and validates it
with SHACL. Results: `semantic/<set>.{kg.nt,report.ttl,json}`.

| Set | Checks | Examples |
|---|---|---|
| protocol (before any data) | 8 | exactly one of each PECO element; every element bound to a defined variable; roles from a SKOS scheme; code lists for categorical variables |
| package (the crate) | 17 | FAIR root metadata (ORCID as a warning); every published column defined; every stage output validated *and* Z3-verified; results trace back (transitively) to spec, raw data and question; checkpoint outputs reviewed by a person |

What only this layer sees: the meaning of the crate as a graph. For example, an action classified as two
kinds at once (OWL disjointness), or lineage broken although every action is "complete" (Z3 counts
fields; SHACL follows the links). Each `semantic_*` probe breaks one such thing with the validator
neutralised and Z3 passing. `formal_package_semantic_result_failed` shows the reverse: Z3 rejects a
crate whose shipped SHACL result did not pass.

## FAIR by design: the RO-Crate

`06_package/crate/` is an RO-Crate 1.2 (`ro-crate-metadata.json`, `ro-crate-preview.html`,
`README.md`) following the Process Run Crate 0.5 conventions. Paths mirror the run folder.

- **Dataset**: input snapshot and cleaned tables (only with `fair.row_level_data: include`,
  otherwise described by checksum as withheld), all derived tables.
- **Data dictionary**: `00_protocol/data_dictionary.csv` and `.json` (Frictionless Table Schema);
  every table entity lists its variables (`variableMeasured`).
- **Research materials**: question, protocol, spec, and under `materials/` the harness,
  contracts, dictionary schema, framework code and all skills.
- **Metadata**: title, description, date, licence, creators, keywords, the research question
  (PECO), `sha256` and size of every file, one `CreateAction` per stage, validator and formal
  set, one `ReviewAction` per approval.
- **Z3 formalisation**: `formal/theory/`, the instances, Z3 output and results of `spec` …
  `report`, and `formal/verify.sh`.

## What the report may claim

The model's estimand is **growth of recorded cases with a known onset date**, not growth of
the outbreak. The verdict is derived by rule and downgraded when the data cannot support it:
if the share of cases with a known onset date changes over the fit window, the verdict is
`uncertain_observation` and the headline says the trend may reflect reporting. See
`skills/epi-report/SKILL.md`.

## Review findings (v0.1) and what changed

| Finding | Change | Probe(s) |
|---|---|---|
| F01 ratchet accepts broken runs | accepted `evals/baseline.json` (human promotion only), required set in `evals/expected.yaml`, failed runs always fail | `score_retry_broken`, `score_removed_case` |
| F02 approval not bound to artifacts | approval records with hashes; resume of the same run; terminal confirmation; `--eval` restricted | `approval_requires_terminal`, `dashboard_approval_requires_pin`, `resume_without_approval`, `resume_after_output_change`, `eval_mode_on_real_spec` |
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

- Z3 does not fit the model: the statistical refit is done by the model validator. Estimates are
  floating point; Z3 checks relations between their exact decimal expansions (durations to 1e-9).
- Instance obligations are only as good as the fact extraction (`framework/formal/facts.R`);
  it is protected and reads upstream sources, but it is R code, not a proof.
- The report's claims are classified by literal phrases; an outbreak-level claim worded
  differently from the patterns in `classify_claims()` would not be detected by Z3 (the
  report is rendered from `results.json`, so this matters only for edited reports).
- The free-text PECO descriptions are not checked against the operational definitions; a human
  does that at the `protocol` checkpoint.
- Only question type `growth_trend` is implemented.
- Imputing onset dates assumes they are missing at random given report date and district; that cannot be
  tested (missingness by observed variables is reported). The nowcast assumes a stable delay over the period
  (checked by the delay diagnostic, which raises a false alarm in 2–5% of stable data but has little power: it caught a
  delay growing from 4 to 10 days in only 20% of simulated runs, where every method was biased) and few delays above
  `max_delay_days`. Onsets imputed before the first known onset are left out,
  which flattens the curve if the outbreak started at the beginning of the series (warned).
- Z3 checks the imputed series grouped by day and by imputation (per-row identities are the validator's): tables
  of thousands of rows under a quantifier are beyond what Z3 decides in seconds.
- RO-Crate validation with an external validator (roc-validator 0.14, `--offline`) passed every
  RO-Crate 1.2 check except the two that must download the JSON-LD context, which this
  environment could not reach. The Process Run Crate profile was not validated externally here;
  CI runs both validators (informational).
- The package step's own Z3 result stays in the run folder (`formal/package.*`): a crate cannot
  contain the checksums of its own verification. The same holds for `semantic/package.*`.
- The semantic layer checks the metadata graph, not data rows; it reads the crate with a local
  subset of the RO-Crate 1.2 context (unknown terms fall back to schema.org); OWL 2 RL derives what
  follows but does not detect what is missing (that is SHACL's job); the lineage shape finds the
  spec, raw data and question by path suffix; the `epi:` namespace is not yet published.
- The `analyse` instance grows with the number of distinct record patterns (district, sex, age,
  onset day, report day; v0.8 used the report week, so v0.9 has more patterns). Tested once with 13,125 raw rows (9,501 patterns): Z3 took 4 s for
  that step. Not tested on large surveillance datasets.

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
| `contracts.yaml` | stage contracts (checks and Z3 obligations) and spec schema |
| `dictionary.yaml` | variable definitions for every contract table |
| `architecture.yaml` | the architecture as data: components, toggles, guarantees, audits (rendered in `docs/ARCHITECTURE_MODEL.md`) |
| `experiments/ablation/` | protocol, fault corpus, runner, results of the component ablation |
| `framework/bend/` | the Bend 2 core of the decision logic: `core.bend`, `LAWS.bend`, `PROOF.bend` (v0.6) |
| `experiments/authoring/` | author-time mutations (R and Bend), runner, results (v0.6) |
| `experiments/specification/` | task-invalid and valid variants, unit tests, property functions, comparator runner, results (v0.7) |
| `experiments/agent/` | draft protocol of the controlled agent study (v0.7) |
| `knowledge/` | the knowledge ledger of real analyses (`ledger.jsonl`, append-only, hash-chained) and the current theory written by `framework/learn.R status` (v0.8) |
| `requirements.yaml` | the requests (v0.2–v0.9) as traced requirements (rendered in `docs/REQUIREMENTS.md`) |
| `run_pipeline.R` | harness |
| `framework/` | lib, validator helper, approve, lint, requirements check, skill standard and template, tool policy, guardrails |
| `framework/formal/` | Z3 layer: `smt.R`, `facts.R`, `prove.R`, `theory/*.smt2` |
| `framework/semantic/` | OWL/SHACL layer: `ontology/epi.ttl`, `shapes/*.ttl`, `context/`, `kg.py`, `check.py` |
| `skills/epi-pipeline/` | orchestrator skill for agents |
| `skills/epi-{protocol,clean,analyse,model,visualise,report}/`, `skills/fair-package/` | `SKILL.md`, `scripts/run.R`, `scripts/validate.R` |
| `docs/` | architecture and requirements |
| `specs/` | analysis specs |
| `evals/` | `simulate.R`, `cases/`, `expected.yaml`, `score.R`, `calibration.R`, results |
| `tests/` | `run_adversarial.R`, `adversarial/probes.R` |
