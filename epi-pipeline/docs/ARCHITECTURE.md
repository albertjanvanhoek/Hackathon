# Architecture v0.7: a formal question, Z3 from start to finish, FAIR by design, OWL/SHACL beside Z3, the architecture as data, and a live dashboard

*Written before the implementation (26 Nov 2026) and updated where the implementation refined it.*

This document describes how v0.2 extends the v0.1 framework (harness, contracts, independent
validators, hash-bound human approvals) with three things:

1. a **formal research question** in PECO form that is fixed before any data is processed and
   that actually determines what is computed;
2. **Z3 (SMT-LIB 2) formalisation from start to finish**: every step, from the spec to the
   published package, carries proof obligations that the harness discharges with Z3;
3. a **FAIR package**: every completed run ends in an RO-Crate 1.2 with the dataset, the data
   dictionary, the research materials, the metadata and the Z3 formalisation.

The full request is broken down into numbered requirements in `requirements.yaml`
(rendered as `docs/REQUIREMENTS.md`). `Rscript framework/check_requirements.R` proves with Z3
that every requirement is implemented by existing files and verified by an existing check,
obligation or probe.

## 1. Pipeline shape

```
spec.yaml ──► PREFLIGHT ──► protocol ─► clean ─► analyse ─► model ─► visualise ─► report ─► package
 (PECO +       schema +      PECO,      ...       ...        ...       ...          ...     RO-Crate 1.2
  fair)        Z3 'spec'     data dict.                                                     06_package/crate/
                  │             │         │         │          │         │           │         │
                  ▼             ▼         ▼         ▼          ▼         ▼           ▼         ▼
            formal/spec   formal/protocol  ...  (one SMT-LIB file + Z3 result per step)  formal/package
                                │                   │
                          checkpoint           checkpoints (clean, model) — human, hash-bound
                     (question locked before
                      any data is cleaned)
```

After every stage the harness requires, in this order:
exit code 0 → contract check → independent validator (`validation.json`, nonce) →
**Z3 obligations** (`formal/<stage>.json`, nonce) → integrity of inputs, code, earlier
outputs and earlier formal results. A stage passes only if all of them pass.

## 2. The formal research question (PECO)

The spec gets a `question:` block. Each element has three layers:

| Layer | Where | Example (population) |
|---|---|---|
| plain language | `spec.yaml` → `question.*.description` | "Unique recorded cases … notified by the cutoff" |
| operational definition, bound to data-dictionary variables and spec values | `00_protocol/question.json` | `district ∈ {North,…}`, `sex ∈ {m,f,unknown}`, `age_years: all`, deduplicated `case_id` |
| formal predicate (SMT-LIB) | `formal/protocol.smt2`, reused in later steps | `(define-fun in_population ((d String) (s String) (ak Bool) (a Real)) Bool …)` |

PECO for the implemented question type `growth_trend`:

- **P** — unique recorded cases (deduplicated case id) in the linelist, notified by the cutoff,
  restricted by `districts`, `sex` and `age_years` (each `all` or a subset). The restriction is
  applied in `analyse` and the formal predicate is evaluated by Z3 against the data.
- **E / C** — symptom onset on day *t+1* versus day *t*, within the fit window (the time frame).
- **O** — number of population cases with a known, plausible onset date per onset day.
- **Effect measure** — log incidence-rate ratio per day (= growth rate *r*), 95% interval;
  derived: doubling/halving time, R (Wallinga–Lipsitch, generation interval from the spec).
- **Missing outcome timing** (cases without onset date) — by default excluded from the counts and
  monitored by the completeness diagnostic; since v0.9 the question may instead impute them, nowcast
  the recent days or count by report date (§12). Whatever is chosen is fixed in the protocol, and the
  drift rule follows from it (not configurable separately).
- **Decision rule** — fixed in `framework/formal/theory/core.smt2`; Z3 proves it is a partition.

The `protocol` stage reads **only the spec**: the question and data dictionary are produced and
approved (checkpoint) before the data are touched, which makes the question a pre-registration
bound by hash to everything that follows.

## 3. Z3 from start to finish

### 3.1 Components (`framework/formal/`, protected like the rest of `framework/`)

| File | Role |
|---|---|
| `theory/core.smt2` | shared definitions: verdict datatype, decision rule, claim-licensing rules |
| `theory/<set>.smt2` | proof obligations per step (`spec`, `protocol`, `clean`, `analyse`, `model`, `visualise`, `report`, `package`, `requirements`), each annotated `;; @obligation id=… kind=… expect=…` |
| `facts.R` | **independent** fact extraction: reads the run's artifacts (never a stage's account of itself where an upstream source exists) and writes SMT-LIB declarations |
| `smt.R` | SMT-LIB emitters (exact decimals, escaped strings, dates as day numbers), Z3 runner, result parser |
| `prove.R` | `Rscript framework/formal/prove.R <set> <spec> <run_dir>` → `formal/<set>.smt2` (self-contained: facts + theory + obligations), `formal/<set>.out` (raw Z3 output), `formal/<set>.json` (per obligation: expected, got, passed) |

Every instance file runs unchanged with `z3 formal/<set>.smt2` (or another SMT-LIB 2.6 solver).

### 3.2 Kinds of obligation

| kind | expect | meaning |
|---|---|---|
| `consistency` | `sat` | the facts (and theory) are satisfiable — the **vacuity guard**: every set starts with `facts_consistent`, otherwise anything would "prove" |
| `theorem` | `unsat` | a universal statement, independent of data (negation is unsatisfiable) |
| `instance` | `unsat` | a property of this run's artifacts (negation unsatisfiable given the facts) |
| `witness` | `sat` | a non-entailment: e.g. the data do **not** entail "the outbreak is growing" |

`unknown` or a timeout fails the obligation.

### 3.3 Obligations per step

| Step | What Z3 checks |
|---|---|
| `spec` (preflight) | cross-field consistency of the spec: onset window ordered, truncation shorter than the observation window, age bands start at 0, strictly increasing and reaching `age_max`, generation interval positive, drift threshold in (0,1], explicit fit window outside the truncated period, population subsets drawn from the reference lists, the population is non-vacuous (witness), checkpoints are stage names |
| `protocol` | **theorems**: the decision rule is a partition (exactly one verdict for every interval and drift flag); each verdict licenses exactly its claim; an outbreak-level claim is never entailed by the data alone; doubling/halving times are positive and ordered for every sign pattern; R is on the same side of 1 as r for any strictly increasing R(r) with R(0)=1. **Instance**: `question.json`'s population equals the spec's, exposure and comparator are distinct and one day apart, the time frame is the specified one, the dictionary has exactly the contract's columns, every PECO variable is in it, and its categorical domains equal the spec's |
| `clean` | raw rows = clean + duplicates + rows without id (counted from the raw file and the ledger); ids unique; every value in the dictionary domain (district, sex, age range, onset and report dates within range) |
| `analyse` | the population count **equals the formal population predicate evaluated over the cleaned records**; the daily outcome series equals, per day, the predicate-restricted count of onset-dated records; weekly = sum of daily per ISO week; series contiguous to the cutoff; completeness proportions within [0,1] |
| `model` | interval ordering; doubling vs halving matches the sign of r; durations positive and equal to log 2/abs(r) at the matching bounds; R on the right side of 1 and monotone in r; fit window inside the observation period and outside the truncated days; window as specified |
| `visualise` | plotted weekly data equal the weekly incidence; total plotted equals the outcome total; exactly the weeks overlapping the truncated period are marked incomplete |
| `report` | the reported verdict is the one entailed by the interval and the drift flag; every claim in the headline is licensed by the verdict; an outbreak-level claim is not entailed (witness) |
| `package` | required contents present; every file in the crate is described and every described file exists; checksums match; every table has a dictionary entry for every column and lists its variables; required metadata present (RO-Crate 1.2, Process Run Crate, licence, creator, date, keywords, research question); every earlier step's formal result passed and is included; row-level policy respected; one complete provenance action per stage |
| `requirements` | every requirement in `requirements.yaml` is implemented by existing files and verified by an existing check, obligation or probe |

### 3.4 What Z3 does not do

Z3 does not fit the model. The statistical refit stays in the model validator. Estimates are
floating point; Z3 receives their exact decimal expansion and checks relations between them
with stated tolerances. Instance obligations are only as good as the fact extraction, which is
why `facts.R` lives in the protected framework and reads upstream sources. These limits are
repeated in the README under "Not verified / known limits".

## 4. FAIR by design: the RO-Crate

`06_package/crate/` is an RO-Crate 1.2 (`ro-crate-metadata.json`, `ro-crate-preview.html`)
following the Process Run Crate profile conventions. Paths inside the crate mirror the run
folder, so every reference in the manifest, log and report still resolves.

| Content | Paths in the crate |
|---|---|
| Dataset | `input/raw.csv`, `01_clean/*.csv` (row level, only if `fair.row_level_data: include`; otherwise described by checksum with access conditions), `02_analyse/*`, `03_model/*`, `04_visualise/*_data.csv` |
| Data dictionary | `00_protocol/data_dictionary.csv` (human), `00_protocol/data_dictionary.json` (Frictionless Table Schema); every CSV entity links its variables (`variableMeasured`) |
| Research materials | `00_protocol/question.json`, `00_protocol/protocol.md`, `input/spec.yaml`, `materials/` (contracts, dictionary schema, harness, skills with scripts, framework code) |
| Metadata and provenance | `ro-crate-metadata.json` (one `CreateAction` per stage and per formal step, `ReviewAction` per human approval), `manifest.json`, `log.jsonl`, `stages/`, `checkpoints/`, `approvals/`, validations, logs |
| Z3 formalisation | `formal/theory/*.smt2`, `formal/<set>.smt2` (self-contained instances), `formal/<set>.out`, `formal/<set>.json`, `formal/verify.sh` (re-runs Z3 on every instance and compares with the recorded output) |
| Report | `05_report/report.md`, `report.html`, `results.json`, figures |

Licence, creators (with ORCID), keywords and an optional identifier come from the spec's
`fair:` block. The package stage is a normal stage: contract, independent validator and Z3
obligations. Its own verification record stays in the run folder (`formal/package.*`) because a
crate cannot contain the checksums of its own verification.

## 5. Changes to existing parts

| Part | Change |
|---|---|
| `contracts.yaml` | v0.2: stages `protocol` and `package`; `formal:` obligation ids per stage; `formal_spec:` for preflight; spec schema for `question.*` and `fair.*` |
| `dictionary.yaml` (new) | variable definitions for every contract table (type, unit, domain, missing coding, PECO role) |
| `run_pipeline.R`, `framework/lib.R` | Z3 preflight; formal step after each validator; formal results in stage records, integrity checks and checkpoint hashes; recursive output digests |
| `framework/approve.R` | approval bound to the formal results as well |
| `framework/lint_skills.R`, `SKILL_STANDARD.md`, template | new section `## Formal obligations`; every listed obligation must exist in the theory |
| `skills/epi-analyse` | applies the population restriction |
| `skills/epi-report` | PECO section, formal-verification section; validator checks both |
| `skills/epi-pipeline` | orchestrator covers drafting the PECO and the `fair:` block, the protocol checkpoint and the crate |
| `tests/`, `evals/` | probes for every new guarantee; eval specs carry the new blocks |
| guardrails, tool policy, CI | `dictionary.yaml`, `requirements.yaml` protected; CI installs Z3 and runs the requirements proof |
| v0.3: `contracts.yaml`, `run_pipeline.R`, `framework/lib.R` | `semantic:` check ids per stage; semantic step after Z3; semantic results in `formal_digest()` (records, integrity, checkpoints, approvals) |
| v0.3: `skills/fair-package`, `theory/package.smt2`, `facts.R` | crate carries `semantic/`; one `CreateAction` per semantic check; Z3 obligation `upstream_semantic_passed` |
| v0.3: `lint_skills.R`, `requirements.yaml`, probes, CI | semantic ids must be targeted shapes and documented; requirements S1–S8 with `semantic:` references; 10 probes; CI installs rdflib, pySHACL, owlrl |

## 6. v0.3: the semantic layer (OWL + SHACL) beside Z3

*Added 30 Nov 2026.* Z3 checks the **values**: arithmetic and logic over facts extracted from a
run. It cannot say what the published metadata *means*, or whether it is connected the way a
reader of the crate will assume. The semantic layer does that, in shared vocabularies, following
the ladder *taxonomy → ontology → knowledge graph → guardrails*:

| Rung | Here |
|---|---|
| taxonomy | `dictionary.yaml`: variables, value types, roles (unchanged) |
| ontology | `framework/semantic/ontology/epi.ttl` (OWL 2 RL): PECO classes (pairwise disjoint), variables and tables, roles as a SKOS scheme, and the alignment that reads RO-Crate (schema.org) as PROV-O |
| knowledge graph | `framework/semantic/kg.py`: the question, the dictionary, the crate metadata and the instrument typing from `contracts.yaml`, built by protected code from upstream sources |
| guardrails | `framework/semantic/shapes/{protocol,package}.ttl` (SHACL) |

**Pick and roll.** New terms only where no existing vocabulary has one: schema.org (what RO-Crate
already uses), PROV-O (`prov:used`, `prov:generated`, `prov:wasGeneratedBy`), SKOS (roles, code
lists), Dublin Core. The `epi:` namespace (`https://albertjanvanhoek.github.io/hackathon/epi#`) is a
placeholder until it is published.

**One node per thing.** The knowledge graph mints the IRIs the crate already uses (`#peco/outcome`,
`#var/<file>/<column>`), so the crate's description and the protocol's definition of a variable meet
on one node. A column the crate measures but the dictionary does not define is then visible as a
node without a definition.

**What reasoning adds** (`check.py`: OWL 2 RL closure with `owlrl`, then SHACL with no further inference):

- `schema:object ⊑ prov:used`, `schema:result ⊑ prov:generated`, `prov:generated ≡ prov:wasGeneratedBy⁻`:
  the crate's actions become PROV-O activities.
- `epi:StageRun`, `epi:Validation`, `epi:FormalVerification`, `epi:SemanticCheck` are **defined** by
  their instrument (OWL equivalence with a `someValuesFrom` restriction) and declared disjoint: the
  reasoner classifies every action; an action that would be two kinds is an inconsistency.
- `epi:dependsOn` is transitive with the property chain `prov:wasGeneratedBy ∘ prov:used`: lineage
  from the report back to the spec, the raw linelist and the question, without listing the path.
- `schema:variableMeasured ⊑ epi:hasVariable`, `epi:hasVariable ≡ epi:inTable⁻`, domain `epi:DataTable`.
- No `rdfs:range` on a property whose target a shape checks: a range would make the reasoner infer
  the very type the shape should find, and the check would hold vacuously.

**Vacuity guards** (the counterparts of Z3's `facts_consistent`): every set starts with
`graph_consistent` (no member of `owl:Nothing`, no node in two disjoint classes), and a targeted
shape with **no focus nodes fails** unless it carries `epi:vacuousAllowed` with the reason (only
`checkpoints_approved`, which has nothing to check in evaluation runs).

**Sets and checks** (`contracts.yaml → semantic:`, run by the harness after Z3):

| Set | Data graph | Checks |
|---|---|---|
| `protocol` (before any data) | `00_protocol/question.json` + `data_dictionary.json` | consistency; exactly one of each PECO element; each has a description and an operational definition and is bound to a defined variable; one confidence level in (0,1); every variable typed, with a role from the scheme, a missing coding and one table; categorical variables have a non-empty SKOS code list; every table has variables |
| `package` (the published crate) | `ro-crate-metadata.json` (local context subset, offline) + the crate's `00_protocol/` + contract typing | the protocol checks again on the published copy; FAIR metadata of the root dataset (licence IRI, creators, ISO date, profile, research question; ORCID as a warning); integrity fields of every file; table columns ⇄ dictionary in both directions; PECO variables published or described as withheld; a completed stage run per stage; every stage output validated and Z3-verified (and semantically checked where required); report outputs depend on spec, raw data and question; checkpoint outputs reviewed by a person |

**How the two layers check each other.**

- The semantic results are written to `semantic/<set>.{kg.nt,report.ttl,json}` with a nonce, and
  `formal_digest()` includes them, so stage records, integrity checks, checkpoints and approvals bind
  them exactly like `formal/<set>.*`.
- Z3's `package` set proves `upstream_semantic_passed`: the crate carries the `protocol` semantic
  results and they passed. SHACL's `stage_outputs_verified` checks the opposite direction: every stage
  output was taken by a Z3 verification.
- Division of labour: values, arithmetic, decision rules, counts against predicates → Z3; meaning,
  structure, links, vocabulary and lineage of the published metadata → OWL/SHACL. Where both look at
  the same thing (e.g. dictionary coverage), they read it from different sources (Z3: CSV headers and
  `data_dictionary.json`; SHACL: the crate's `variableMeasured` graph).

**In the crate**: `semantic/ontology/`, `semantic/shapes/`, `semantic/context/`, the `protocol` set's
knowledge graph, SHACL report and result, `semantic/verify.sh` (re-runs `check.py` from
`materials/` on the crate's own files and compares the knowledge graph byte for byte and the
per-check results), and one `CreateAction` per semantic check with instrument `#pyshacl`.

**Limits.** The shapes check the metadata graph, not the data rows (Z3 does the rows). The local
JSON-LD context covers the terms the package skill writes; an unknown term still maps to schema.org
through `@vocab`. OWL 2 RL is a rule profile: it derives what follows from the axioms but does not
reason about what is missing (open world) — closed-world requirements are SHACL's job. The lineage
shape finds the spec, raw data and question by path suffix. External ontologies are aligned by
axioms in `epi.ttl`, not imported.

## 7. v0.4: the architecture as data, and an experiment that switches components

*Added 30 Nov 2026.* Two questions: *what is the architecture, exactly?* and *what does each part add?*

**The model** (`architecture.yaml`, rendered as `docs/ARCHITECTURE_MODEL.md`) lists every component that
can stop, record or certify a run: where it acts, what it reads and checks, which requirements it
guarantees, whether an evaluation run may switch it off (`toggle`), and which components audit it.
Planned components (Lean, SPARQL competency questions, ODRL) are in the model as `planned`.
`framework/check_architecture.R` proves with Z3 (`theory/architecture.smt2`) that the model is well
formed and agrees with the code: every active component guarantees existing requirements and is
implemented by existing files; the model's toggles are exactly the harness's (`COMPONENT_TOGGLES`);
planned components cannot be switched; the stage gate names real components; and every switchable
guard is audited by another component.

**Switches.** `run_pipeline.R <spec> --eval --disable=validator,z3` runs without those components;
the harness refuses `--disable` for real analyses. The configuration goes into `manifest.json`,
`run_status.json` and the crate (`#configuration`, `#component/<toggle>`). A disabled guard is
*declared*, never silently missing: the report says Z3 did not run; the crate writes provenance
actions and ships `formal/`/`semantic/` only for components that ran; the package validator, Z3
(`validator_enabled`, `semantic_enabled`) and SHACL (`stage_outputs_verified`, `configuration_declared`)
check against the recorded configuration. Without this, switching one guard off would make the
guards that audit it raise false alarms — the components are coupled through the record, and the
model makes that coupling explicit (`audits`).

**The experiment** (`experiments/ablation/`, protocol pre-registered in PECO form): a classified fault
corpus derived from the adversarial probes; designs leave-one-out, single, full and factorial;
outcomes detection, catching component, late detection, silent harm to the published conclusion,
false alarms, and time per component. `--check` (used in CI on a small design) asserts that the
experiment is sound: no false alarms, no injection errors, and every fault caught with all
components on. Agent-mode runs (natural defects, tokens, retries, review time) are the next step.

## 8. v0.5: a live run dashboard

*Added 1 Dec 2026.* A run used to be visible only through its terminal output and, afterwards, its
files. Now every logged event re-renders `<run_dir>/dashboard.html` (`framework/dashboard.R` with
`framework/dashboard_template.html`), and `outputs/index.html` lists every run in the output folder.

- **What it shows:** the locked research question with its PECO elements; what is happening now
  ("model is being checked by Z3", since when); a *plate* of stages × gates (stage script, contract,
  validator, Z3, OWL/SHACL, integrity) with states passed, failed, running, waiting, switched off
  and not reached; per stage the outputs, every validator check, every Z3 obligation (expected/got)
  and every SHACL shape (focus nodes, violations), and on a stop the problems and the end of the
  stage log; the activity feed; and the configuration (which components ran).
- **Live:** the harness logs `step_start` before each gate, `stage_contract` and `stage_done`; the page
  reloads every 2 s while the run is going and stops reloading when it ends. Self-contained: no
  network, no server; it opens from disk, a CI artifact or a shared folder.
- **The agent next to the pipeline:** the guardrail hook (`protect_paths.py`, now wired for every
  tool) appends each call to `outputs/agent_activity.jsonl`: time, tool, target (path or first 240
  characters of a command, never file contents), allowed or blocked with the reason. The dashboard
  shows the calls in the run's time window, so a reviewer sees what the agent read, ran and tried.
- **Observes only.** It decides nothing and is not part of the integrity or approval hashes (it is
  not copied into the crate). A rendering error is caught and never stops a run
  (`dashboard_never_breaks_run`); `EPI_DASHBOARD=0` switches it off, which the ablation runner does
  so rendering does not enter the timings (`--dashboards` keeps it on).

## 9. v0.6: a proof-checked core and author-time faults

*Added 5 Dec 2026.* Every guard so far acts **while a run happens**, on that run's outputs. The ablation's
faults are of the same kind: code appended to a stage script corrupts what the stage just computed. An agent
that writes or improves a skill makes a different kind of mistake: it edits the logic, and the edit is wrong
only for some inputs. A run-time guard sees such a fault only if some run reaches the edited branch.

**The Bend core** (`framework/bend/`, Bend 2 from bendlang/bend) writes the deterministic decision logic once:

| Function | Restates | Laws (`LAWS.bend`) |
|---|---|---|
| `verdict_of(drift, lo, hi)` | `verdict_of` in `core.smt2` | drift overrides; growing iff lo > 0; declining iff hi < 0 and not lo > 0; uncertain iff the interval includes 0 (`protocol.smt2` `verdict_rule_partition`) |
| `licensed(claim, verdict, asc)` | `licensed_*` in `core.smt2` | one primary claim per verdict; outbreak claims need the ascertainment assumption |
| `first_week_days(weekday)` | `monday` in `core.smt2` | the first week of a series ends on Sunday (ISO weeks) |
| `in_age(rule, age)` | `pop_age` in `peco.smt2` | unknown age is outside a range; no range includes everyone; both bounds inclusive |

Interval bounds enter as signs (`Neg`, `Zer`, `Pos`): Bend 2 has no real numbers, so the fit, durations and R
stay with Z3 and the validators. `PROOF.bend` proves every law by case analysis and two lemmas on `Nat`;
`bend PROOF.bend` prints ALL PROOFS CHECK in about 0.2 s. The core does not run in the pipeline yet: the R
scripts still execute. It is in the architecture model as `bend_core`, acting `on_code_change`, outside the
run-time stage gate, so the run-time ablation is unchanged.

**The experiment** (`experiments/authoring/`): eight mutations, written before the run, each applied to the
R script (pipeline run on the five evaluation cases, every guard on) and to `core.bend` (proof checker,
`PROOF.bend` unchanged). Six break a law (counterexample stated), two are equivalent on valid inputs.
Results (`results/v0.6-pilot/`): the run-time guards stopped a mutant only in the cases that reach its
branch (9 of 30 runs with law-breaking mutants, all by the validator); the checker refused all six
law-breaking mutants at the law that states the broken rule, accepted one equivalent mutant, and refused
the other because the laws also cover intervals with lo > 0 > hi, which the pipeline never produces.

**Limits.** The laws are only as precise as their wording; a refused edit may have a different proof; the
proven kernel check (`bend PROOF.bend --verdict`) was not run; CI does not yet install Bend.

## 10. v0.7: specification adequacy and testing comparators

*Added 6 Dec 2026, after a methodological review of the paper.* The review showed two implementations that
satisfy `LAWS.bend` but are wrong for the task (every known age admitted to every age range; increase and
decrease claims swapped). A checked proof relates code to a law; it says nothing about whether the law says
what the task means.

**Strengthened laws.** `spec.bend` defines the intended predicates independently of `core.bend`, so a law can
no longer change meaning when a helper in the code changes. `LAWS_v2.bend` states the verdict laws on valid
intervals (lo ≤ hi) instead of every pair of bounds, ties each claim to its verdict for both values of the
ascertainment flag, states age membership for every range (a reversed range admits nobody), and adds witness
laws that every verdict occurs. `PROOF_v2.bend` splits every proof on all constructors, so benign rewrites
that compute the same values keep their proofs where possible.

**Experiment** (`experiments/specification/`, exploratory): 15 variants of the core (the eight author-time
mutations, six task-invalid variants and one valid alternative) through six arms on the same core: both proof
sets, a bounded exhaustive check of both law sets, 29 targeted unit tests and 100 seeded random inputs per
v0.7 law. Results (`results/v0.7`): the v0.6 laws admitted 6 of 12 task-invalid variants (4 also with their
proofs accepted); the v0.7 laws admitted none; unit and random tests caught all 12 too; one valid alternative
satisfies the v0.7 laws but needs a new proof. On this small, finite core, well-chosen tests matched the
proofs; the gain came from stating the requirements completely.

**Agent study.** `experiments/agent/PROTOCOL.md` drafts the controlled comparison the paper's broader claim
needs (arms: baseline, structured specification, executable checks, diagnostic feedback), with open decisions
marked.

**Still open.** `--verdict` (needs Lean 4.34.0) was not run; the Bend core is still not called by the
pipeline; the architecture checks establish toggle agreement, file existence, references and the declared
audit relations, not that each guard runs where declared.
## 11. v0.8: a formal hypothesis and a learning loop

*Added 6 Dec 2026.* The PECO question says what is measured; until v0.8 nothing said what was expected.
A hypothesis is now an optional, versioned part of the spec, stated before the data:

```yaml
hypothesis:
  id: H1
  version: 1
  statement: "Recorded cases double at least every 14 days."
  rationale: "Why this is expected, from sources other than these data."
  parameter: growth_rate          # the question's effect measure
  region: {at_least: 0.0495}      # at_least: x | at_most: x | between: [a, b] | outside: [a, b]
```

**Stated before the data.** `check_spec` refuses a malformed hypothesis before the run. The protocol stage
locks it with the question (`hypothesis_matches_spec`; Z3 `hypothesis_well_formed`, `hypothesis_falsifiable`)
and records its *empirical content*: the share of the plausible range of r ([−1, 1] per day) that would
contradict it. "r ≥ 0.0495" forbids 52% of that range; "−0.1 ≤ r ≤ 0.1" forbids 90%. A hypothesis that
forbids nothing (`at_least: -1`) is refused: it cannot be tested.

**Compared with the observation.** The outcome is a fixed function of the interval, the region and the drift
flag (`hyp_outcome_of` in `core.smt2`): *not assessable* if ascertainment drifted, else *supported* if the
whole 95% interval lies in the region, *contradicted* if none of it does, *inconclusive* otherwise. Z3 proves
the three soundness theorems once (`protocol.smt2`) and, per run, that the reported outcome is the one the
numbers give (`report.smt2: hypothesis_outcome_entailed`); the validator recomputes it independently
(`hypothesis_assessed`). The report has a section "Hypothesis versus observation".

**Closing the loop.** A completed run with a hypothesis appends one line to `knowledge/ledger.jsonl`
(`framework/learn.R record`): hypothesis, estimate, interval, drift, outcome, md5 sums of its sources, and a
sha256 hash chained to the previous line. Before the next run the harness snapshots the ledger into the run
(`input/ledger.jsonl`, read-only, in the RO-Crate) and Z3 checks the spec's hypothesis against it
(`learning.smt2`). A new version is admitted only if:

| obligation | rule |
|---|---|
| `ledger_chain_intact` | no line was edited, removed or reordered |
| `version_in_sequence` | version n+1 revises version n of the same id (`revises: H1@n`) |
| `revision_cites_all_evidence` | `accounts_for` lists every earlier assessable run of the lineage |
| `revision_accounts_for_evidence` | none of those runs contradicts the new region |
| `revision_changes_claim` | the region differs from its predecessor's |
| `revision_stays_falsifiable` | some plausible value of r would still contradict it |

These are the rules of the learning step, stated as obligations: a revision may not ignore evidence, may not
survive by restating what was refuted, and may not escape refutation by becoming empty.
`Rscript framework/learn.R status` writes the current theory: per lineage, the current version, its standing
(supported so far, not yet decided, contradicted and awaiting revision) and the runs that contradict it, as
`THEORY.md` and as `theory.smt2`, which Z3 re-checks against the ledger. The theory amended by observation is
this sequence of versions and the evidence each version had to account for.

**Example** (probes `revision_*`, evaluation ledger). H1@1 (r ≥ 0.0495) is supported on the clean-growth case
and contradicted on the declining case. A version 2 citing only the first run is refused; "r ≥ 0" is refused
(the declining run contradicts it); restating version 1 is refused; "−0.1 ≤ r ≤ 0.1", citing both runs, is
admitted, supported, and recorded; its content rose from 52% to 90%.

**Limits.** The revision rule is a closed-form rule on intervals, not a measure of evidence: "not
contradicted" is weaker than "supported", and an interval overlapping the region counts as compatible. A
lineage pools runs of different datasets and populations without asking whether they share a parameter;
deciding that a run belongs to a lineage is the analyst's act. The outcome is about recorded cases with known
onset, as the question is. Not yet built: hypotheses scored on data collected after they were stated
(prediction rather than explanation), severity or Bayesian measures of support, and Bend laws for
`hyp_outcome_of`.

## 12. v0.9: messy observation processes — missing onset dates, reporting delay, report date

Real linelists rarely have an onset date for every case, and the most recent days are always
incomplete. Up to v0.8 the pipeline had one answer to both: count only cases with an onset date,
drop the last `right_truncation_days`, and downgrade the verdict when onset completeness drifts.
v0.9 keeps that as the default and adds three options to the outcome of the `growth_trend`
question. They are part of the PECO question, so they are chosen **before the data**, locked at the
`protocol` checkpoint and proved by Z3 to equal the spec.

```yaml
question:
  outcome:
    description: "..."
    date_basis: onset        # onset (default) | report
    missing_onset: impute    # exclude (default) | impute     (onset basis only)
    recent_days: nowcast     # trim (default)    | nowcast    (onset basis only)
model:
  right_truncation_days: 2   # with nowcast: only these last days are left out
  adjustment:                # optional; defaults shown
    imputations: 20
    max_delay_days: 28
    donor_window_days: 7
    min_donors: 10
    seed: 1
    delay_drift_days: 2
```

### 12.1 Methods (base R, `skills/epi-model/scripts/adjust_core.R`)

- **Imputation of missing onset dates.** For a case reported on day *r* in district *d* without
  an onset date, a delay is drawn from cases with both dates reported within ±`donor_window_days`
  of *r* in district *d* (all districts when *d* has fewer than `min_donors`; the window doubles
  when needed). Onset = *r* − delay. This assumes onset dates are **missing at random given the
  report date and district** — not testable; `02_analyse/missingness.csv` shows whether
  missingness depends on district, sex, age band or report week, and the model warns when it
  depends on sex or age, which the imputation does not condition on.
- **Nowcast of recent days.** The cumulative delay distribution *F* is estimated from cases with
  both dates by the reverse-time (chain-ladder) estimator, which corrects for right truncation at
  the cutoff. The expected count on onset day *t* is λ(*t*)·*F*(cutoff − *t*), so log *F* enters the
  log-linear growth model as an offset: recent days contribute with the weight they deserve
  instead of being dropped or biasing *r* downward.
- **Uncertainty.** M = `imputations` series are built, each from an approximate Bayesian bootstrap
  of the donor cases (so the uncertainty of the delay distribution is carried too). The growth
  rate is fitted to each and pooled with Rubin's rules, with Barnard–Rubin degrees of freedom.
  Without imputation and nowcast M = 1 and the result is the v0.8 fit exactly.
- **Report-date fallback.** With `date_basis: report` the outcome is counted by report date;
  onset dates are not used. Growth by report date equals growth by onset only if the delay is
  stable, which the delay diagnostic checks on the cases that do have both dates.

### 12.2 Which drift matters: one rule

A diagnostic of the observation process downgrades the verdict only if the chosen method does not
correct for it. `observation_drift_of` in `core.smt2` is the single definition:

| outcome handling | onset completeness drift | delay drift |
|---|---|---|
| onset, exclude (default) | counts | — (v0.8 rule exactly) |
| onset, exclude, nowcast | counts | counts |
| onset, impute (trim or nowcast) | corrected by imputation | counts |
| report date | not used | counts |

The delay diagnostic is a log-linear quasi-Poisson trend of the delay on onset day, over cases
with onset at least `max_delay_days` before the cutoff (fully observed delays); drift if p < 0.05
and the mean changes by at least `delay_drift_days`. Like the completeness diagnostic it raises a
false alarm in about 2–5% of stable data, but it has **little power**: when the mean delay grew from
4 to 10 days in the calibration it fired in only 20% of runs, while every method was biased
(`evals/calibration_adjusted.md`). A stable delay is therefore an assumption the diagnostic can
contradict, not one it can confirm.

### 12.3 Verification

| layer | what is added |
|---|---|
| spec preflight | `check_outcome_handling` (lib.R); Z3 `outcome_handling_consistent` |
| protocol | validator `outcome_handling_matches_spec` (claim subject, number of series, drift sources, outcome variable); Z3 `outcome_handling_matches_spec`, `drift_rule_covers_uncorrected_bias` |
| analyse | `report_onset_counts.csv`, `missingness.csv`; validator recomputes both (the test without glm); Z3 `report_onset_matches_predicate`, `missingness_counts_match_predicate`; the outcome series follows `date_basis` (`pop_outcome_on`) |
| model | `imputations.csv` (every series), `delay_distribution.csv`; the validator refits every series and pools independently, checks conservation and onset ≤ report, recomputes *F* and both drift diagnostics; Z3 `adjustment_as_protocol`, `imputation_conserves_cases`, `nowcast_fraction_valid`, `observation_drift_by_rule` |
| report | verdict from the drift rule; every claim names the protocol's subject (e.g. "recorded cases by onset date (missing onset dates imputed, recent days corrected for reporting delay)"); the unadjusted estimate is shown for comparison |
| evaluation | cases `missing_onset_nowcast`, `completeness_drift_imputed`, `report_date_only`; `evals/calibration_adjusted.R` |

Z3 works on the series grouped by day and by imputation: tables of a few thousand rows under a
quantifier are beyond what Z3 decides in seconds, so the per-row identities are the validator's.

### 12.4 Limits

Imputation cannot repair onset dates that are missing *because of* their value (MNAR), nor a
population whose ascertainment changes; the nowcast assumes a delay distribution that is stable
over the period (checked) and delays rarely longer than `max_delay_days` (warned). Time-varying
delays, a joint model of delay and growth (EpiNow2-style), and imputation conditioned on age and
sex are the next steps.

