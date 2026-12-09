# Evaluating run-time safeguards and specification-based checks in an agent-ready epidemiological pipeline: an ablation and mutation feasibility study

6 December 2026 · Albert Jan van Hoek · Working draft, revised after a methodological review

*Snapshot of the working draft kept as a Claude Doc; edits made there after this date are not included here. The first draft (5 Dec 2026) is in this file's git history.*

## Abstract

**Background.** Agent-run analyses are increasingly wrapped in guardrails (validators, SMT solvers, ontology shapes, hooks and proof-checked languages), but the contribution of each guard to a scientific workflow is seldom measured.

**Methods.** A feasibility study on an outbreak-analysis pipeline in R with five switchable run-time guards, in three parts. (i) Component ablation: 27 author-designed faults under 12 configurations on one base case. (ii) Author-time pilot: eight mutations of the decision logic, applied to the R scripts (five evaluation cases, every guard on) and to a separate Bend 2 core whose laws restate the pipeline's Z3 theorems. (iii) Specification adequacy and testing comparators: 15 implementation variants of the core checked against the original and strengthened laws (proofs and a bounded exhaustive check), 29 targeted unit tests and seeded random property tests.

**Results.** On the 25 faults applicable in every configuration, all five guards stopped 25 runs and the best single guard (the validator) 20. With every guard off one run stopped by crashing, and 9 of the 12 faults planned as conclusion-relevant changed the published result unnoticed. The five-case suite caught 3 of 6 law-breaking mutants (9 of 30 runs), with no undetected change of a published conclusion; the proof checker refused all six. The original laws admitted 6 of 12 task-invalid variants, two of them found by an external reviewer, and their unchanged proofs accepted 4. The strengthened laws admitted none, and their proofs accepted 2 of 3 valid alternatives; the third needs a new proof. Targeted unit tests and random property tests also caught every task-invalid variant.

**Conclusions.** The method measures containment and latent-defect detection per component. On this small, finite decision core, well-chosen tests caught as much as proofs: the decisive step was stating the requirement precisely, as a law or as a test. The verified core does not yet run inside the executed analysis. Whether formalization improves an agent's scientific work requires the controlled agent study outlined here.

## 1. Introduction

Agent-run data analysis is being wrapped in more and more guardrails, but the value of each layer is usually asserted rather than measured. This paper tests a method for measuring it in one scientific workflow: describe the guard architecture as data, make guards switchable, inject classified faults and code mutations, and record what each guard catches, what passes, what it costs and when it raises false alarms.

The setting is outbreak analytics. A WHO hackathon asked for agent skills (SKILL.md files) for data cleaning, analysis, modelling and visualisation. An error in such a pipeline rarely crashes; it produces a plausible growth rate, a wrong verdict or a headline the data do not license, and that output can feed a public-health decision.

Formal methods are one proposed answer: probabilistic generation inside, logical constraints outside. That idea is not new (Section 2). What is missing for scientific workflows is evidence on what each kind of check adds, at which moment, against which alternative, and at what cost.

The question splits into claims that need different evidence. This study addresses the first two and starts on the third.

| Claim | Evidence here | Evidence still needed |
| --- | --- | --- |
| Guards stop faulty artifacts before release | Ablation on an author-designed corpus, one base case | Unseen faults, varied data, benign controls, release outcomes |
| Formal checks find logic defects that the evaluation inputs miss | Mutation pilot and testing comparators on one small core | Independently built mutants, larger domains, mature-tool replication |
| Formalization improves the specification itself | Two law gaps found by review, strengthened laws, variant corpus | Prospective revision logs, blinded fidelity judgments |
| Formal feedback improves an agent's work | None | Controlled agent study (Section 7) |
| The workflow is worth its cost | Check timings only | Authoring, repair, maintenance and review time |

Contributions:

1. A reference pipeline, epi-pipeline, that takes a raw linelist to a report and an RO-Crate, with five switchable run-time guards (contract check, independent validator, Z3 obligations, OWL/SHACL checks, integrity) and hash-bound human approvals.
2. A component ablation with explicit applicability per fault, and a separation of guard detections from crashes.
3. An author-time mutation pilot that applies the same edits to the executed R logic and to a separate proof-checked Bend 2 core.
4. A specification-adequacy experiment: task-invalid implementations that satisfy the original laws, strengthened laws, and the same variants against targeted unit tests, random property tests and a bounded exhaustive check.
5. A draft protocol for a controlled agent study that isolates structured specification, machine enforcement and diagnostic feedback.

## 2. Background and related work

Combining language models with formal tools is established; this paper's contribution is narrower: a component-level evaluation of such checks inside one scientific workflow, with explicit estimands, permitted claims, provenance and costs.

**Language models with solvers and verifiers.** Logic-LM translates natural-language problems into symbolic form, solves them and refines the translation on solver errors [10]. SatLM has the model write declarative specifications for a solver instead of solving steps itself [11]. Clover checks consistency between code, docstrings and formal annotations [12]. The vericoding benchmark measures synthesis of programs from formal specifications in Dafny, Verus and Lean [13]. These works show that formal feedback can filter and steer generation; they also show that a correct solver answer depends on a faithful translation of the question.

**Ontologies as guardrails.** Coyle [1] frames the agent loop as a data flow with checks between steps, exposed as pre- and post-tool-use hooks, and proposes a ladder from glossary and taxonomy to ontology, knowledge graph and constraints, built from reused vocabularies (schema.org, SKOS, PROV-O [9]) and checked with Pydantic, SHACL [2], SPARQL and rule languages. SHACL validates a graph against stated shapes; passing shapes says nothing about whether the represented meanings are true.

**SMT solving.** Z3 [3] decides satisfiability for formulas in supported theories (arithmetic, strings, datatypes and others) and can also answer `unknown` [16]. The pipeline uses it to check that facts extracted from a run satisfy stated obligations; what it stores is the solver's verdict, re-checkable by running the solver again, not an independently checked proof certificate.

**Proof-checked programming.** Dafny, F\* and Lean let code carry machine-checked proofs. Bend 2 [4], released on 17 September 2026, aims at agent-written code: people write invariants in `LAWS.bend`, the agent writes proofs in `PROOF.bend`, and the checker refuses an edit whose proof does not check. An early review [5] found it immature (thin standard library, hand-written proofs, no library output) and best suited to small verified cores. Its documentation separates the ordinary checker from a kernel mode (`--verdict`) built on a small Lean-verified core.

**Testing.** Mutation testing judges a test suite by seeding small code changes and counting how many it detects [6, 7]. Property-based testing generates inputs for executable properties and shrinks counterexamples [14]. Both are cheaper than proofs and belong in any comparison with them. Simulation studies of statistical methods follow the ADEMP structure with Monte Carlo uncertainty [15].

## 3. The pipeline under test

epi-pipeline takes a raw outbreak linelist to a report and an RO-Crate in eight stages. Each stage is a SKILL.md file with a deterministic R script that an agent runs, and a harness decides, independently of the stages, whether a run is valid.

![Every stage passes the same five gates; three stop for a person](paper/fig1-pipeline.png)

*Figure 1. epi-pipeline · 8 stages, 5 run-time gates, 3 checkpoints, and the separate Bend core.*

A run stops at the first gate that fails. The dashed box is the Bend core (Section 4): a separate copy of the decision logic of analyse and report, checked when its own code changes; the pipeline does not call it yet.

**The question comes first.** The protocol stage reads only the spec and turns its PECO question into operational definitions, a data dictionary and a fixed decision rule. A person approves it before any data are cleaned, and the approval is bound by hash to everything that follows. This makes the question a prospectively specified protocol for each run; it is not registered externally.

**The estimand is narrow on purpose.** The model estimates growth of recorded cases with a known onset date, not growth of the outbreak. The verdict (growing, declining, uncertain, or uncertain_observation) follows from the 95% interval of the growth rate r and a test for drift in onset-date completeness. Three kinds of statement are kept apart: calling an interval above zero "growing" is a reporting convention; stable case ascertainment, needed for any outbreak-level claim, is an empirical assumption that linelist data cannot test; and nominal interval coverage is a statistical property, checked by simulation rather than by the decision rule.

**Every run publishes its evidence.** The RO-Crate 1.2 [8] holds the dataset (or its checksums, when row-level data are withheld), the data dictionary, the research materials, provenance per stage and approval, and the Z3 and OWL/SHACL results with scripts that re-check them.

**Five synthetic cases calibrate it.** Clean growth, messy growth, decline, completeness drift and slow overdispersed growth are simulated with known truth. With 200 seeds per scenario and stable completeness, the 95% interval of r covered the true value in 92.5% (growth), 93.0% (slow, overdispersed), 94.5% (decline) and 91.5% (flat) of runs, each with a Monte Carlo standard error of about 1.8 percentage points; telling chance from undercoverage in the flat scenario needs more repetitions (about 1,900 for a standard error of 0.5 points). With onset completeness drifting from 25% to 100%, coverage was 0% and the drift test fired in every run, so every report there said uncertain_observation.

## 4. Guard components

Five run-time guards can be switched off in evaluation runs. A sixth component, the Bend core, is checked when code is written; it is a separate implementation of selected logic and does not yet run in the pipeline.

| Component | Acts | Checks | Reads from |
| --- | --- | --- | --- |
| Contract check | after each stage | expected output files and columns exist (`contracts.yaml`) | the stage's outputs |
| Independent validator | after each stage | recomputes the stage's result per record, day and week; refits the model; checks figures and report text | upstream data, never the stage's own account |
| Z3 obligations | after each validator | consistency, theorems, run-level instances and non-entailment witnesses (63 obligations over 8 stage sets); stores solver verdicts | facts extracted by protected R code from upstream artifacts |
| OWL/SHACL checks | protocol stage and package | graph conditions on the metadata: PECO elements bound to defined variables, roles from a SKOS scheme, lineage from report back to spec, raw data and question | knowledge graph built from the question, dictionary and crate |
| Integrity | after every stage and at every exit | inputs, code, earlier outputs and earlier formal results unchanged (hashes) | read-only input snapshot, manifest |
| Bend core | when its code is edited | the decision rule, claim licensing, ISO week start and age rule satisfy their laws for every input (v0.7 laws: Section 5.5) | `spec.bend`, `LAWS_v2.bend`, `core.bend` |

Three further components are not switched. Human approvals at the protocol, clean and model checkpoints are bound to hashes of inputs, spec, code, outputs and formal results. A hook blocks agent writes to protected paths and records every tool call. A dashboard observes only. In the scripted experiments approvals are given automatically and no agent acts, so these components are not evaluated here.

A disabled guard is written into the manifest and the crate, and the guards that audit it check against that declaration; otherwise switching one guard off would make its auditors raise false alarms.

The guards are diverse in code but not independent in information. The validator and the Z3 facts are computed by different code from the same upstream data, dictionary, estimand and question, written by the same author. A shared upstream mistake would reach both.

The decision rule shows why a check on the code itself is worth testing. The rule exists three times: as `verdict_of` in `core.smt2`, where Z3 proves it is a partition; in the report stage's R script, which runs; and in that stage's validator. Z3 checks the running copy only on the facts of each run, so a change in a branch that no run reaches passes every run-time guard until real data reach it.

## 5. Method

Three experiments share one pipeline: a run-time ablation (5.3), an author-time mutation pilot (5.4) and a specification-adequacy and testing-comparator experiment (5.5).

### 5.1 The architecture as data

`architecture.yaml` lists every component that can stop, record or certify a run: where it acts, what it reads and checks, which requirements it guarantees, whether an evaluation run may switch it off, and which components audit it. A Z3 theory checks facts extracted from this model and from the harness. What it establishes is limited to: the model's switchable components equal the harness's toggle list; every declared implementing file exists; component references are well formed; the validator, Z3 and the semantic layer are each audited by another active component (the contract check and integrity are not required to be); and planned components cannot be switched. It does not establish that each guard is invoked where the model says, that it enforces every requirement named for it, or that a gate cannot be bypassed. The 69 adversarial probes test some of that behaviour (for example, that a run with a deleted validation result fails), not all of it.

### 5.2 Switches

`run_pipeline.R <spec> --eval --disable=validator,z3` runs without the named guards; the harness refuses `--disable` for real analyses. The configuration enters the manifest, the run status and the RO-Crate, and auditing guards check against it.

### 5.3 Run-time ablation

Each fault is one defect injected into an otherwise correct evaluation run: R code appended to a stage script that corrupts what the stage computed, an edit to the crate after packaging, or a change to the spec. The 27 faults were designed by the author, most from an adversarial review of v0 (24 Nov 2026), with knowledge of the guards; they are a development corpus, not a sample of agent defects. Each is labelled in advance with whether it can change the published conclusion.

| Class | Faults | Example |
| --- | --- | --- |
| Computation | 6 | daily counts reversed; fit window shifted; R fabricated |
| Metadata | 4 | crate file undescribed; licence not an IRI |
| Question | 4 | population widened after approval; outcome not bound to a variable |
| Claim | 3 | headline flipped; outbreak-level claim added |
| Data | 3 | case dropped in cleaning; value outside its domain |
| Provenance | 3 | lineage broken; an action classified as two kinds |
| Structure | 2 | contract column renamed; garbage figure |
| Tampering | 2 | raw data changed; earlier output changed |

Two faults corrupt the output of a guard (a validation result, a Z3 result) and cannot be injected when that guard is off. 25 faults apply in every configuration; contrasts between configurations use this common set.

Designs: leave-one-out (all on, each off, all off) and single (all off, each alone), 12 configurations together, one base case (clean growth), one replicate: the pipeline is deterministic, so counts are exact for this corpus and carry no sampling uncertainty.

Outcomes: whether the run stopped, and why: stopped by a named guard, or by a stage crashing; a crash is not counted as a guard detection. Further: the guard that stopped it first, and undetected changes of the published conclusion, measured by a conclusion signature (verdict, headline, estimates and report body against the control run). The signature is a screen for differences, not a judgment of scientific harm. False alarms are counted on 12 control runs, one per configuration.

### 5.4 Author-time mutation pilot

Run-time faults corrupt a result; they do not model a wrong edit. The pilot applies eight edits of the decision logic, of the kind an agent makes while writing a skill, to two implementations: the R stage script, run through the pipeline on each of the five evaluation cases with every guard on, and the Bend core, checked with `PROOF.bend` left unchanged. Six edits break a law (each with a hand-written counterexample); two are intended to be harmless. The pairs are matched in intent, not always in form: the R harmless control reverses a comparison where the Bend one commutes a conjunction, and the weekday rule in Bend covers the first week of a series, not ISO date arithmetic across years.

A refused edit can mean a counterexample to a law, or only that the old proof no longer checks although a new one exists. For the six law-breaking edits the counterexamples settle it; for the two harmless ones the checker's answer is reported as such.

### 5.5 Specification adequacy and testing comparators

Added on 6 Dec 2026 after an external methodological review, as an exploratory experiment with no expectations written down beforehand.

**Two law sets.** `LAWS.bend` (v0.6) is the pilot's. `LAWS_v2.bend` (v0.7) states the laws with predicates written independently of the core (`spec.bend`), so an edit cannot change a helper and the law that uses it together; holds the verdict laws on valid intervals (lo ≤ hi); ties every claim to the verdict that licenses it for both values of the ascertainment flag; states age membership for every range, with a reversed range admitting nobody; and adds witnesses that every verdict occurs.

**Variants.** The eight pilot mutations plus seven new variants: six task-invalid ones (the review's two counterexamples, a wrong claim mapping in three forms, a dropped lower age bound, and an edit of the helper that `LAWS.bend` itself uses) and one valid alternative. Each variant gets four labels: *task-correct* (by hand, against the requirements); *specification-compliant* with v1 or v2 (the laws hold on a bounded grid of inputs); and *proof accepted* with v1 or v2 (the unchanged proofs check).

**Arms.** All on the same Bend core: the two proof sets; the bounded exhaustive check (bounds from −2 to 2 by sign, every verdict, claim, flag and weekday, ages 0–5 with ranges 0–4); 29 targeted unit tests whose expected values come from the requirements; and 100 seeded random inputs per v2 law, biased towards boundaries, without shrinking. The end-to-end arm (the R pipeline on five cases) is available for the eight pilot mutations only.

### 5.6 Expectations

Stated before the first full ablation run (30 Nov 2026) and unchanged since:

1. With every component on, every fault is detected and no control run raises an alarm.
2. With every component off, no fault is detected, and faults that touch the conclusion mostly cause silent harm.
3. Validators and Z3 largely back each other up for data, computation and claim faults.
4. Metadata and provenance faults in the crate graph are lost when the semantic layer is removed.
5. Tampering faults are lost when integrity is removed.
6. The semantic layer and Z3 each add a few seconds per run; contract and integrity checks are close to free.

Stated before the author-time pilot (5 Dec 2026):

7. Run-time guards detect a mutation only when some evaluation case reaches the mutated branch.
8. The Bend checker rejects every mutation that breaks a law, independent of the evaluation cases.
9. Mutations that pass the Bend checker are equivalent with respect to the laws; each names a property the laws do not state.

Expectation 9 runs in one direction (accepted implies equivalent). It cannot be refuted by an equivalent edit being refused, and it confuses two cases that the four labels of 5.5 keep apart: an accepted harmless rewrite, and an accepted wrong implementation.

## 6. Results

Together the five run-time guards stopped every applicable fault, with no alarm in 12 control runs, but no single guard came close. In the pilot the proof checker refused all six law-breaking edits, where the five-case suite caught three. In the comparator experiment the original laws admitted half of the task-invalid variants; the strengthened laws, targeted unit tests and random tests each rejected all of them.

### 6.1 Run-time ablation

![On 25 faults every configuration faces, all five guards stop 25; the best single guard 20](paper/fig2-ablation.png)

*Figure 2. Source: `experiments/ablation/results/v0.4-full` · 12 configurations, 25 common faults, 1 replicate, 30 Nov 2026.*

The validator does most of the work: with everything on it stops 19 of the 27 faults first (the semantic layer 4, integrity 2, the contract check and Z3 one each). Removing it loses three faults that no other guard catches: a garbage figure, an incomplete cleaning ledger and an R value invented in the report text. Removing the semantic layer loses four on its applicable set (three on the common set): an outcome bound to no variable, a variable without a role, broken lineage and an action classified as two kinds. Removing integrity loses one (an earlier output changed); removing Z3 or the contract check loses none.

Z3 alone stops 16 of the 25 common faults and, with the validator off, catches most of what the validator catches. Its contribution on this corpus is overlap; whether its separate code adds resilience against a faulty validator needs faults aimed at the validator and at shared upstream facts.

Stops by a crash are not detections. With every guard off, one of 25 runs stopped because a later stage crashed on a renamed column; the same crash accounts for one stop each under OWL/SHACL only and integrity only. The contract check alone stops that fault before the crash, with a clearer message.

With every guard off, 10 of the 25 applicable faults changed the conclusion signature: 9 of the 12 labelled in advance as conclusion-relevant, and `value_outside_domain`, labelled as not. That the advance labels missed one is itself a result; whether the change matters scientifically was not adjudicated.

A control run with everything on took 20.9 s, of which Z3 5.3 s, the semantic layer 5.1 s and the validators 3.3 s; contract and integrity checks took under 0.1 s. These are single runs on one two-core machine.

Against the expectations of Section 5.6: 1 held for the corpus (all 27 stopped; no alarm in 12 controls, on one base case). 2 was not met as stated: one run stopped, by a crash, while no guard was on; 9 of 12 conclusion-relevant faults caused silent changes. 3 and 6 held. 4 and 5 held in part: three of the five metadata and provenance faults, and one of the two tampering faults, were also caught by the validator. The protocol lists two later corrections, to fault applicability and to the conclusion signature, with their reasons.

### 6.2 Author-time pilot

Six law-breaking and two harmless edits were applied to the R scripts (five cases each, every guard on) and to the Bend core (`PROOF.bend` unchanged).

| Mutation | Effect on the laws | Bend checker | Run-time: runs stopped | Stopped by |
| --- | --- | --- | --- | --- |
| Lower bound inclusive (≥ 0 counts as growing) | breaks a law | refused | 0 of 5 | none |
| Upper bound inclusive (≤ 0 counts as declining) | breaks a law | refused | 0 of 5 | none |
| Completeness drift ignored | breaks a law | refused | 1 of 5 | validator |
| Weeks start on Sunday | breaks a law | refused | 5 of 5 | validator |
| Upper age bound exclusive | breaks a law | refused | 0 of 5 | none |
| Outbreak claim without ascertainment | breaks a law | refused | 3 of 5 | validator |
| Declining test before growing test | equivalent on valid intervals | refused | 0 of 5 | none |
| Operands swapped (R: comparison; Bend: conjunction) | equivalent | accepted | 0 of 5 | none |

Four quantities, kept apart:

- **Mutant level:** the five-case suite caught 3 of the 6 law-breaking mutants on at least one case; the proof checker refused 6 of 6.
- **Run level:** 9 of the 30 runs with a law-breaking mutant were stopped.
- **Release level:** none of the 21 completed runs published a changed conclusion.
- **Latent defects:** the three uncaught mutants give a wrong answer only on inputs absent from the cases: an interval bound of exactly zero, or an age-restricted population.

A mutant is caught at run time only if a case reaches the edited code, the edit changes a value, the change reaches an output, and a guard checks that output. Reaching the code is not enough: for the two inclusive-bound mutants every case evaluates the edited comparison, but only a bound of exactly zero would give a different answer. Expectation 7 held in this form, as a property of these five cases and these guards.

The checker refused each law-breaking mutant at the law that states the broken rule, in about 0.2 s, against 13.8 s for an average pipeline run (including runs that stopped early): an operation timing, not an end-to-end comparison. Expectation 8 held. The refused order swap is not a checker error: it breaks the v0.6 law, which also covers intervals with lo > 0 > hi that the model never produces; the law's domain was wider than the operational domain.

### 6.3 Specification adequacy and testing comparators

The variants were checked against both law sets and by every comparator arm (`experiments/specification/results/v0.7`). *Compliant* means the laws hold on the bounded grid; *proof* means the unchanged proofs were accepted; *caught* means the arm rejected the variant.

| Variant | Task-correct | Compliant v1 | Proof v1 | Compliant v2 | Proof v2 | Unit tests | Random tests |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Six law-breaking pilot mutants | no | no | no | no | no | caught | caught |
| Age: every known age in range (review) | no | yes | no | no | no | caught | caught |
| Increase and decrease claims swapped (review) | no | yes | yes | no | no | caught | caught |
| Outbreak growth claim on a declining verdict | no | yes | yes | no | no | caught | caught |
| Uncertain and reporting claims swapped | no | yes | yes | no | no | caught | caught |
| Age: lower bound ignored | no | yes | no | no | no | caught | caught |
| Helper changed: zero counts as positive | no | yes | yes | no | no | caught | caught |
| Declining test before growing test | yes | no | no | yes | yes | · | · |
| Operands of a conjunction swapped | yes | yes | yes | yes | yes | · | · |
| Age test with bounds in the other order | yes | yes | yes | yes | no | · | · |

The original laws admitted 6 of the 12 task-invalid variants, and their unchanged proofs accepted 4. The edit of `Z.is_pos` shows why laws must not use the code's own helpers: the v0.6 law changed meaning with the helper, and every proof still checked. The strengthened laws admitted none of the 12 and kept 2 of the 3 valid alternatives; the third satisfies them but needs a new proof, because the v0.7 proof of age membership relies on the conjunction's order. Under v0.6 the same alternative passed, because in the single-age law both conjuncts are identical.

The 29 unit tests and the random tests also caught all 12 task-invalid variants and passed all 3 valid alternatives. Every check took about 0.2 s. On this core the proof added no detection beyond well-chosen tests; what removed the gaps was stating each requirement completely, which the tests and the v2 laws both do. The tests were written by the author, who knew the mutation corpus, so this is a favourable case for testing.

## 7. Next: a controlled agent study

The scripted experiments say nothing about whether formalization improves an agent's work. A draft protocol (`experiments/agent/PROTOCOL.md`) sets out the study that could; it is frozen with a timestamped commit before the first confirmatory session.

**Primary hypothesis.** Under a fixed resource budget, agents that work from a structured specification with executable formal feedback produce more scientifically acceptable final analyses than agents using a strong testing-and-review workflow, as judged on held-out tasks by assessors who do not know the arm.

| Arm | What the agent gets | Contrast |
| --- | --- | --- |
| A | task brief, runnable tests, one round of conventional review | strong baseline |
| B | A plus the same facts as a structured specification (PECO, dictionary, decision rule, permitted claims) | structured articulation |
| C | B plus executable checks with pass/fail feedback | machine enforcement |
| D | C plus counterexamples and a repair loop with as many rounds as A's review | informative feedback |

**Tasks.** 12 families of five kinds: implement a requirement, repair a defect, extend legitimately, interpret an ambiguous result, and refuse a question the data cannot answer. At least a third fall outside what the checks cover. Tasks, hidden tests and admissible answers come from someone who did not build the guards, and are sealed before the run.

**Phases.** First with an expert-reviewed specification held fixed (can agents obey correct laws?), then with agents drafting the specification (can they write correct ones?), judged blind by two epidemiologists.

**Outcomes.** Each final submission is classified as valid result released, faulty result released, fault correctly blocked, correct work unnecessarily blocked, justified or unjustified abstention, infrastructure failure, or budget exhausted. Acceptable means a valid release, or abstention on a task specified in advance as unanswerable. The pipeline's own guards are never the only judge.

**Analysis.** Sessions nested in tasks and families; all assigned sessions analysed in their arm; the primary contrast D − A as a paired difference with a family-level bootstrap interval; other contrasts as estimates without significance tests. A pilot of 12 families × 4 arms × 3 sessions (144 sessions) sizes the confirmatory run.

**Open decisions.** The model and version, the budget per session, who writes the sealed tasks, who assesses, and the smallest difference worth acting on.

Other extensions, in order of priority: wire the Bend core into the pipeline with a bridge specification (missing values, NaN, rounding near zero, reversed intervals) or prove correspondence with the R code; behavioural conformance probes for the architecture (a guard skipped while still declared, a stale result, publication after a failed gate); a sealed fault corpus by a separate author, with injection success and applicability recorded; a diagnostic replay in which every guard inspects the same faulty snapshot; evaluation cases that reach the boundaries; a replication with Z3 proving the same laws universally; and lifecycle cost (specification, proof repair, maintenance under changed requirements).

## 8. Discussion and limitations

The study shows that guard contributions can be measured per component, per moment and against a fair alternative. Its findings are properties of one pipeline, one author-designed corpus and one small decision core.

**Containment is not the whole outcome.** "The run does not complete" rewards a system that refuses everything. Here it was useful because the corpus contained only faulty runs and a few controls; with real work, unnecessary blocks and abstentions matter as much as faults released, which is why the agent study scores final work, not stops.

**Case coverage bounds run-time coverage.** All five run-time guards were on, and three law-breaking mutants still passed every run, because no case reached their distinguishing inputs. Adding cases that reach the boundaries may buy more than adding guards.

**Stating the requirement did the work.** The original laws looked complete and admitted half of the task-invalid variants; two of the gaps were found by an outside reviewer, not by the checker. Once the requirements were stated completely, as v2 laws or as 29 boundary tests, every task-invalid variant was rejected, by proofs and tests alike. On a core this small and this finite, a proof adds no detection over good tests; its advantage, coverage of every input, should show on larger or unbounded domains, which this study does not test. Proofs also carried a maintenance cost that tests did not: a valid rewrite of the age rule needed a new proof.

**Laws must not borrow the code's vocabulary.** A law written with the implementation's own helper changes meaning when the helper changes. Independent predicates (`spec.bend`) closed that gap; the same holds for SHACL shapes and Z3 obligations that read facts computed by pipeline code.

**The verified core is not the executed analysis.** The Bend core is a second implementation of selected logic; the R scripts still produce the report. Until the pipeline calls the core, or a bridge proves the two agree on a stated domain (including missing values and values near zero), the proofs say nothing about the published numbers.

Limitations:

- Faults, mutations, variants, laws and unit tests were all written by the same author with an AI assistant, with knowledge of the guards; detection rates are rates over these corpora, not over defects in the wild.
- The ablation uses one base case; counts are exact for the corpus and carry no sampling uncertainty, but generalization remains uncertain.
- Task-correctness and equivalence were judged by hand; the bounded grid is evidence of compliance, not proof.
- "Stopped by" records the first guard to stop a run; overlapping capabilities are visible only through the leave-one-out and single designs.
- Bend 2 is about 11 weeks old and its compiler largely AI-written; only its ordinary checker was run, not the kernel mode (`--verdict`), which needs Lean 4.34.0.
- Timings come from single runs on one two-core machine, with different Z3 versions in the ablation (4.8.12) and the pilot (5.5.0).
- Human checkpoints and the write-protection hook were not exercised: no agent acted and approvals were automatic.

## 9. Conclusion

In a fixed synthetic benchmark, component ablation showed complementary and overlapping contributions of five run-time guards. A mutation pilot found that the Bend proof checker refused six selected law-breaking edits, where the five-case suite caught three of them on at least one case. Strengthening the laws removed six task-invalid implementations that the original laws admitted, and targeted tests did the same at equal cost. The results demonstrate a method for measuring containment, latent-defect detection and specification adequacy in this pipeline. They do not establish that formalization improves an agent's reasoning or protects against scientific misinterpretation in general; that requires the controlled agent study, independent assessment of specification fidelity, and verification that reaches the executed analysis.

## 10. Availability and references

Everything is in [albertjanvanhoek/hackathon](https://github.com/albertjanvanhoek/hackathon), folder `epi-pipeline/`, branch `bend-core-v0.6` (which also holds v0.7). Each result folder records the commit it ran on: the ablation `9caee4b` (`experiments/ablation/results/v0.4-full`, Z3 4.8.12), the author-time pilot `8141c06` (`experiments/authoring/results/v0.6-pilot`, Z3 5.5.0) and the specification experiment `af5d3f7` (`experiments/specification/results/v0.7`). The protocols are `experiments/ablation/PROTOCOL.md` (with its amendments), `experiments/authoring/README.md`, `experiments/specification/README.md` and the draft `experiments/agent/PROTOCOL.md`. The Bend checker was the [bendlang/bend](https://github.com/bendlang/bend) source at commit 7ac3ae5, run with Bun 1.4.4. The methodological review of 5 Dec 2026 that prompted v0.7 is acknowledged with thanks.

1. Coyle F. [Ontologies as Guardrails for Agents](https://www.youtube.com/watch?v=438fSpJ-FjE). AI Engineer, 29 Nov 2026.
2. W3C. [Shapes Constraint Language (SHACL)](https://www.w3.org/TR/shacl/). W3C Recommendation, 2017.
3. de Moura L, Bjørner N. Z3: an efficient SMT solver. TACAS 2008, LNCS 4963: 337–340.
4. Taelin V et al. [Bend 2](https://github.com/bendlang/bend): a fast language that blocks AI mistakes via proof. Released 17 Sep 2026.
5. Akita F. [New AI-focused language just released: Bend 2](https://akitaonrails.com/en/2026/09/19/new-ai-language-just-released-bend-2/). 19 Sep 2026.
6. DeMillo RA, Lipton RJ, Sayward FG. Hints on test data selection: help for the practicing programmer. Computer 1978; 11(4): 34–41.
7. Jia Y, Harman M. An analysis and survey of the development of mutation testing. IEEE Transactions on Software Engineering 2011; 37(5): 649–678.
8. Soiland-Reyes S et al. Packaging research artefacts with RO-Crate. Data Science 2022; 5(2): 97–138.
9. W3C. [PROV-O: the PROV ontology](https://www.w3.org/TR/prov-o/). W3C Recommendation, 2013.
10. Pan L, Albalak A, Wang X, Wang WY. [Logic-LM: empowering large language models with symbolic solvers for faithful logical reasoning](https://aclanthology.org/2023.findings-emnlp.248/). Findings of EMNLP 2023: 3806–3824.
11. Ye X, Chen Q, Dillig I, Durrett G. [SatLM: satisfiability-aided language models using declarative prompting](https://papers.nips.cc/paper_files/paper/2023/hash/8e9c7d4a48bdac81a58f983a64aaf42b-Abstract-Conference.html). NeurIPS 2023.
12. Sun C, Sheng Y, Padon O, Barrett C. Clover: closed-loop verifiable code generation. SAIV 2024: 134–155.
13. Bursuc S, Ehrenborg T, Lin S et al. [A benchmark for vericoding: formally verified program synthesis](https://arxiv.org/abs/2509.22908). arXiv:2509.22908, 2025.
14. Claessen K, Hughes J. QuickCheck: a lightweight tool for random testing of Haskell programs. ICFP 2000.
15. Morris TP, White IR, Crowther MJ. [Using simulation studies to evaluate statistical methods](https://pmc.ncbi.nlm.nih.gov/articles/PMC6492164/). Statistics in Medicine 2019; 38: 2074–2102.
16. Z3 project. [Basic commands](https://microsoft.github.io/z3guide/docs/logic/basiccommands/). Z3 guide.
