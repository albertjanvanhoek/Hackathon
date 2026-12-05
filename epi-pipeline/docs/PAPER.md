# Measuring what each guardrail adds: component ablation for agent-run epidemiological pipelines

5 December 2026 · Albert Jan van Hoek · Working draft

*Snapshot of the working draft kept as a Claude Doc; edits made there after this date are not included here.*

## Abstract

**Background.** Agent-run data analyses are protected by stacked guardrails (validators, SMT proofs, ontologies with SHACL shapes, hooks and, recently, proof-checked languages), but what each layer adds is rarely measured.

**Methods.** We built an agent-ready outbreak-analysis pipeline in R with five switchable run-time guards, described its architecture as data proved consistent with the code, and injected a pre-classified corpus of 27 faults under 12 configurations. We then added author-time faults: eight mutations of the decision logic, applied both to the R stage scripts (run on five evaluation cases with every guard on) and to a Bend 2 core whose laws restate the pipeline's Z3 theorems.

**Results.** All five guards together stopped 27 of 27 faults with no false alarms; the best single guard stopped 21 of 26. With all guards off, 9 of 12 conclusion-relevant faults changed the published result unnoticed. Run-time guards stopped a mutant only when an evaluation case reached the mutated branch, missing 21 of 30 runs with law-breaking mutants. The Bend checker refused all six law-breaking mutants in about 0.2 s each, and also refused one edit that was harmless for every input the pipeline produces.

**Conclusions.** Guard value can be measured per component and per moment. Run-time guards are bounded by case coverage; proof-checked cores remove that bound for discrete logic, at the cost of writing laws that say exactly what is meant.

## 1. Introduction

Agent-run data analysis is being wrapped in more and more guardrails, but the value of each layer is asserted rather than measured. This paper proposes a method to measure it: describe the guard architecture as data, make every guard switchable, inject a classified corpus of faults, and record what each guard catches, what slips through, what it costs, and when it raises false alarms.

The setting is outbreak analytics. A WHO hackathon asked for agent skills (SKILL.md files) for data cleaning, analysis, modelling and visualisation. An error in such a pipeline does not crash; it produces a plausible growth rate, a wrong verdict or a headline the data do not license, and that output can feed a public-health decision.

The current answer to agent error is neurosymbolic: probabilistic reasoning on the inside, logical constraints on the outside. Validators, SMT solvers, ontologies with SHACL shapes, agent hooks and, most recently, proof-checked programming languages such as Bend 2 are all offered as that outer layer. They overlap, each costs run time and maintenance, and without measurement there is no basis for choosing which to keep.

The guards also act at different moments. Most check a run's outputs while the pipeline runs. A proof-checked language checks the code when an agent writes or edits it, for every possible input. A useful method has to measure both kinds on one scale.

Contributions:

1. A reference pipeline, epi-pipeline v0.5, that takes a raw linelist to a report and an RO-Crate, with five switchable run-time guards (contract check, independent validator, Z3 proof obligations, OWL/SHACL semantic checks, integrity) and hash-bound human approvals.
2. The guard architecture as data (`architecture.yaml`), proved consistent with the harness by Z3, so that a switched-off guard is declared in the run record and never silently missing.
3. A pre-registered ablation protocol: a fault corpus in eight classes, leave-one-out, single, full and factorial designs, and outcomes for detection, silent harm to the conclusion, false alarms and time.
4. An extension to author-time faults: mutations of the stage logic itself, and a proof-checked core in Bend 2 as the guard that targets them.
5. Preliminary results from 12 configurations × 27 faults, and a plan for agent-mode runs at the hackathon.

## 2. Background

Four lines of work supply the guards measured here; none of them measures its own contribution inside a stack.

**Ontologies as guardrails.** Coyle [1] frames the agent loop as a data flow with guardrail opportunities between steps, exposed in practice as pre- and post-tool-use hooks. He proposes a ladder from glossary and taxonomy to ontology, knowledge graph and finally constraints, built from reused vocabularies (schema.org, SKOS, PROV-O [9]) and checked with Pydantic, SHACL [2], SPARQL and rule languages. The pipeline here follows that ladder for its metadata (Section 4).

**SMT verification.** Z3 [3] decides satisfiability of first-order formulas over arithmetic, strings and datatypes. Stating a property's negation and obtaining `unsat` proves the property for the given facts; this gives run-level certificates that anyone can re-check with the solver.

**Proof-checked programming languages.** Dafny, F\* and Lean let code carry machine-checked proofs. Bend 2 [4], released on 17 September 2026, aims this at agent-written code: a human writes invariants in `LAWS.bend`, the agent writes proofs in `PROOF.bend`, and the checker rejects an edit whose proof does not close. It has dependent types, affine values and termination checking by default, and compiles to C, CUDA and Metal. An early independent review [5] found it immature, with a thin standard library, hand-written proofs and no library output, and placed its best fit at small verified pure cores.

**Ablation and mutation testing.** Ablation, switching components off to attribute performance, is standard in machine learning. Mutation testing [6, 7] judges a test suite by seeding small code changes and counting how many the suite detects. This paper combines the two: switch guards off, seed faults in outputs and in code, and attribute detection to the guard that made it.

## 3. The pipeline under test

epi-pipeline takes a raw outbreak linelist to a report and an RO-Crate in eight stages. Each stage is a SKILL.md file with a deterministic R script that an agent runs, and a harness decides, independently of the stages, whether a run is valid.

![Every stage passes the same five gates; three stop for a person](paper/fig1-pipeline.png)

*Figure 1. epi-pipeline v0.6 · 8 stages, 5 run-time gates, 3 checkpoints, 1 author-time core.*

A run stops at the first gate that fails. The dashed box is the Bend core added in Section 4; it acts before any run.

**The question comes first.** The protocol stage reads only the spec and turns its PECO question into operational definitions, a data dictionary and a fixed decision rule. A person approves it before any data are cleaned, so the question works as a pre-registration bound by hash to everything that follows.

**The estimand is narrow on purpose.** The model estimates growth of recorded cases with a known onset date, not growth of the outbreak. The verdict (growing, declining, uncertain, or uncertain_observation) follows by rule from the 95% interval of the growth rate r and a test for drift in onset-date completeness; an outbreak-level claim additionally needs stable case ascertainment, which linelist data cannot test.

**Every run publishes its evidence.** The RO-Crate 1.2 [8] holds the dataset (or its checksums, when row-level data are withheld), the data dictionary, the research materials, provenance per stage and approval, and the Z3 and OWL/SHACL results with scripts that re-check them.

**Five synthetic cases calibrate it.** Clean growth, messy growth, decline, completeness drift and slow overdispersed growth are simulated with known truth. Over 200 seeds per scenario the 95% interval of r covers the truth in about 93–94% of runs when completeness is stable.

## 4. Guard components

Five run-time guards can be switched off in evaluation runs; a sixth, the Bend core, acts at author time and is added by this paper.

| Component | Acts | Checks | Reads from |
| --- | --- | --- | --- |
| Contract check | after each stage | expected output files and columns exist (`contracts.yaml`) | the stage's outputs |
| Independent validator | after each stage | recomputes the stage's result per record, day and week; refits the model; checks figures and report text | upstream data, never the stage's own account |
| Z3 obligations | after each validator | consistency, theorems, run-level instances and non-entailment witnesses per stage (63 obligations over 8 stage sets) | facts extracted by protected code from upstream artifacts |
| OWL/SHACL semantic checks | protocol stage and package | meaning and links of the metadata: PECO elements bound to defined variables, roles from a SKOS scheme, lineage from report back to spec, raw data and question | knowledge graph built from the question, dictionary and crate |
| Integrity | after every stage and at every exit | inputs, code, earlier outputs and earlier formal results unchanged (hashes) | read-only input snapshot, manifest |
| Bend core (pilot) | when stage code is written or edited | the decision rule, claim licensing, ISO week start and age-range rule satisfy their laws for every input | `LAWS.bend`, the core's source |

Three further components are not switched in the experiment. Human approvals at the protocol, clean and model checkpoints are bound to hashes of inputs, spec, code, outputs and formal results. A guardrail hook blocks writes to protected paths and records every agent tool call. A live dashboard observes only.

The guards are coupled through the record. A disabled guard is written into the manifest and the crate, and the guards that audit it check against that declaration; without this, switching one guard off would make its auditors raise false alarms and contaminate the measurement.

The decision rule illustrates why an author-time guard is needed. It exists three times: as `verdict_of` in `core.smt2`, where Z3 proves it is a partition; in the report stage's R script, which runs; and in that stage's validator. Z3 checks the running copy only on the inputs a run happens to produce, so a change to an untested branch passes every run-time guard until real data reach it.

## 5. Method

The method has four parts: a machine-checked model of the architecture, switches that the record declares, a classified fault corpus, and a pre-registered protocol that fixes designs, outcomes and expectations before the first full run.

### 5.1 The architecture as data

`architecture.yaml` lists every component that can stop, record or certify a run: where it acts, what it reads and checks, which requirements it guarantees, whether an evaluation run may switch it off, and which components audit it. A Z3 theory proves the model well formed and in agreement with the code: the model's toggles equal the harness's, every switchable guard is audited by another component, and planned components cannot be switched. Measurement then refers to components that are known to exist and to act where the model says.

### 5.2 Switches

`run_pipeline.R <spec> --eval --disable=validator,z3` runs without the named guards; the harness refuses `--disable` for real analyses. The configuration enters the manifest, the run status and the RO-Crate, and auditing guards check against it.

### 5.3 Run-time fault corpus

Each fault is one defect injected into an otherwise correct evaluation run, by R code appended to a stage script, by an edit to the crate metadata after packaging, or by a change to the spec. Most derive from an adversarial review of v0 (24 Nov 2026); each is tagged with whether it can change the published conclusion.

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

### 5.4 Author-time faults (new)

Run-time faults corrupt an output after it is computed; they model a bad result, not a bad edit. Author-time faults are mutations of the stage logic itself, of the kind an agent makes while writing or improving a skill: a strict inequality made non-strict, two verdicts swapped, an off-by-one in the ISO-week calculation, a dropped term in a sum. Each mutation is applied to two implementations of the same logic: the R stage script, run through the pipeline on every evaluation case, and the Bend core, checked against its laws. Equivalent mutants (changes that preserve the laws) are recorded as such, because they show where a law is weaker than intended.

### 5.5 Designs and outcomes

Designs: leave-one-out (all on, each off, all off), single (all off, each alone), full (both, 12 configurations) and factorial (all 32 subsets, for interactions). The pipeline and corpus are deterministic, so one replicate gives exact counts; replicates measure timing only.

Primary outcome: the run does not complete. Secondary: the component that stopped it, whether it stopped at a later stage than the fault, silent harm (undetected and the published conclusion differs from the control run), false alarms on control runs, and seconds per run and per component. Effect measures: the difference in detection against the comparator, the faults lost when a component is removed, and the faults it catches alone.

### 5.6 Expectations

Stated before the first full run, unchanged since:

1. With every component on, every fault is detected and no control run raises an alarm.
2. With every component off, no fault is detected, and faults that touch the conclusion mostly cause silent harm.
3. Validators and Z3 largely back each other up for data, computation and claim faults.
4. Metadata and provenance faults in the crate graph are lost when the semantic layer is removed.
5. Tampering faults are lost when integrity is removed.
6. The semantic layer and Z3 each add a few seconds per run; contract and integrity checks are close to free.

Added for author-time faults, before the pilot was run:

7. Run-time guards detect a mutation only when some evaluation case reaches the mutated branch.
8. The Bend checker rejects every mutation that breaks a law, independent of the evaluation cases.
9. Mutations that pass the Bend checker are equivalent with respect to the laws; each one names a property the laws do not state.

## 6. Preliminary results

Together the five run-time guards stopped all 27 faults with no false alarms, but no guard alone came close, and a proof-checked core refused the six law-breaking edits that the run-time guards missed in 21 of 30 runs.

### 6.1 Run-time ablation

![No guard alone stops more than 21 of 26 faults; all five stop 27 of 27](paper/fig2-ablation.png)

*Figure 2. Source: `experiments/ablation/results/v0.4-full` · 12 configurations × 27 faults, 1 replicate, 30 Nov 2026.*

The validator does most of the work: it is first to catch 19 of 27 faults with everything on. Removing it loses three faults that no other guard backs up (a garbage figure, an incomplete cleaning ledger, an R value invented in the report text). Removing the semantic layer loses four (an outcome bound to no variable, a variable without a role, broken lineage, an action classified as two kinds), all in the question and provenance classes. Removing integrity loses one (an earlier output changed). Removing Z3 or the contract check loses none.

Z3 is redundant on this corpus but not useless: alone it stops 16 of 26 faults, and with the validator off it takes over most of the validator's catches. Its value is independence, which a corpus of faults that the validator already catches cannot show.

Cost per run with everything on: 20.9 s for a control run, of which Z3 took 5.3 s, the semantic layer 5.1 s and the validators 3.3 s; contract and integrity checks took under a tenth of a second. With every guard off, 10 of 25 applicable faults changed the published conclusion without being noticed.

Against the expectations in Section 5.6: 1, 3 and 6 held. Expectation 2 held: one fault of 25 was stopped, by a crash, and 9 of the 12 faults that can touch the conclusion changed it unnoticed. Expectations 4 and 5 held only in part: three of the five metadata and provenance faults and one of the two tampering faults were also caught by the validator.

### 6.2 Author-time pilot

Eight mutations were applied to the R scripts and to the Bend core (Section 5.4), and the pipeline ran each R mutant on all five evaluation cases with every guard on.

| Mutation | Effect on the laws | Bend checker | Run-time guards: runs stopped | Stopped by |
| --- | --- | --- | --- | --- |
| Lower bound inclusive (≥ 0 counts as growing) | breaks a law | refused | 0 of 5 | none |
| Upper bound inclusive (≤ 0 counts as declining) | breaks a law | refused | 0 of 5 | none |
| Completeness drift ignored | breaks a law | refused | 1 of 5 | validator |
| Weeks start on Sunday | breaks a law | refused | 5 of 5 | validator |
| Upper age bound exclusive | breaks a law | refused | 0 of 5 | none |
| Outbreak claim without ascertainment | breaks a law | refused | 3 of 5 | validator |
| Declining test before growing test | equivalent on valid intervals | refused | 0 of 5 | none |
| Operands of a conjunction swapped | equivalent | accepted | 0 of 5 | none |

The run-time guards stopped a mutant exactly when a case reached the mutated branch (expectation 7). The drift mutant was caught only in the completeness-drift case, the outbreak-claim mutant only in the three growing cases, and the week mutant in every case because every case aggregates by week. No case has an interval bound at exactly zero or an age-restricted population, so three mutants passed every run unnoticed; none changed a published conclusion, because none of their branches was reached.

The Bend checker refused all six law-breaking mutants (expectation 8), each at the law that states the broken rule, in about 0.2 s per check against 13.8 s per pipeline run. Expectation 9 held only in part: it accepted the swapped conjunction but refused the reordered tests, which are equivalent for every interval the pipeline produces. The laws quantify over all intervals, including lo > 0 > hi, so they are stricter than the pipeline needs; adding the precondition lo ≤ hi would make that edit provable.

## 7. Planned experiments

The next step replaces our faults with an agent's: the same harness, switches and outcomes, with an LLM agent writing and editing the stage skills at the WHO hackathon.

| Experiment | Question | What it adds to the method |
| --- | --- | --- |
| Agent mode | Which guards catch the defects an agent actually makes while building skills? | Natural defects instead of a designed corpus; tokens, retries and human review time as cost outcomes |
| Factorial design | Do guards interact, so that a pair catches what neither catches alone? | All 32 subsets of the five run-time guards |
| Bend in the loop | Does an agent given `LAWS.bend` converge on correct code, and at what retry cost? | The R decision logic replaced by the compiled Bend core; refused edits counted as retries |
| Boundary and population cases | Does the run-time arm catch the boundary mutations once a case reaches them? | Evaluation cases with an interval bound at 0 and with an age-restricted population |
| Planned components | What do Lean certification of the real-number lemmas, SPARQL competency questions and ODRL policies add? | Three components already in the architecture model as planned |
| Scale | Do the guards stay affordable on surveillance-sized data? | Z3's analyse instance grows with distinct record patterns (4 s for 9,501 patterns) |

Agent mode changes the statistics. Natural defects are a sample, not a fixed corpus, so detection rates get confidence intervals, and repeated sessions on the same task measure how much a guard's value varies between agents and prompts.

## 8. Discussion and limitations

The measurements change the question from "is this guard good?" to "what does it add, given the others, and when?". On this corpus the answer differs sharply between guards, and the largest gap is not between guards but between moments: run-time guards cannot see a fault in a branch that no case reaches.

**Redundancy is not uselessness.** Z3 loses nothing when removed, yet stops 16 of 26 faults alone. Its value is that it does not share the validator's code or assumptions; a corpus of faults the validator already catches measures overlap, not independence. Faults aimed at the validator itself, and agent-mode defects, are needed to price that independence.

**Case coverage bounds run-time coverage.** Stacking run-time guards did not help with untested branches: all five were on, and three law-breaking mutants passed every run. The binding constraint is the evaluation set, so adding cases may buy more than adding guards. A proof-checked core removes that dependence for the logic it covers, at about 0.2 s per check.

**Laws are definitions.** The Bend core shifts work from testing to stating. The refused order swap shows a law stricter than needed, and the accepted conjunction swap shows that acceptance only means the stated laws hold. Writing laws is the same task as agreeing on definitions in an ontology: the guard is only as good as the agreed meaning of growing, declining and the population.

**What the core cannot cover.** Bend 2 has no real numbers (F32 is axiomatic), so the growth-rate fit, durations and R stay with Z3 and the validators. The core covers the discrete decision logic only, and it does not yet run in the pipeline: the R implementations are still what executes.

Limitations:

- The faults and mutations are ours, designed with knowledge of the guards; detection rates are rates over this corpus, not over defects in the wild.
- The ablation uses one base case; the pipeline is deterministic, so counts are exact but carry no sampling uncertainty.
- The pilot has eight mutations, and equivalence was judged by hand.
- "Caught by" records the first guard to stop a run; later guards may also have caught the fault, which only the leave-one-out and single designs reveal.
- Bend 2 is about 11 weeks old, its compiler is largely AI-written and unaudited, and its proven kernel check (`--verdict`) was not run here.
- Timings come from one machine with two cores.

## 9. Availability and references

Code, fault corpora, protocols and results are in [albertjanvanhoek/hackathon](https://github.com/albertjanvanhoek/hackathon), folder `epi-pipeline/`: branch `ablation-v0.4` for the run-time ablation and `bend-core-v0.6` for the Bend core and the author-time experiment (`experiments/authoring/`). The Bend checker used was the [bendlang/bend](https://github.com/bendlang/bend) source at commit 7ac3ae5, run with Bun 1.4.4.

1. Coyle F. [Ontologies as Guardrails for Agents](https://www.youtube.com/watch?v=438fSpJ-FjE). AI Engineer, 29 Nov 2026.
2. W3C. [Shapes Constraint Language (SHACL)](https://www.w3.org/TR/shacl/). W3C Recommendation, 2017.
3. de Moura L, Bjørner N. Z3: an efficient SMT solver. TACAS 2008, LNCS 4963: 337–340.
4. Taelin V et al. [Bend 2](https://github.com/bendlang/bend): a fast language that blocks AI mistakes via proof. Released 17 Sep 2026.
5. Akita F. [New AI-focused language just released: Bend 2](https://akitaonrails.com/en/2026/09/19/new-ai-language-just-released-bend-2/). 19 Sep 2026.
6. DeMillo RA, Lipton RJ, Sayward FG. Hints on test data selection: help for the practicing programmer. Computer 1978; 11(4): 34–41.
7. Jia Y, Harman M. An analysis and survey of the development of mutation testing. IEEE Transactions on Software Engineering 2011; 37(5): 649–678.
8. Soiland-Reyes S et al. Packaging research artefacts with RO-Crate. Data Science 2022; 5(2): 97–138.
9. W3C. [PROV-O: the PROV ontology](https://www.w3.org/TR/prov-o/). W3C Recommendation, 2013.
