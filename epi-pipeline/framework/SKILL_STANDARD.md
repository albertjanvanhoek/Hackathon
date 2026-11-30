# Skill standard (v0.2)

Every stage skill in this framework meets this standard. `Rscript framework/lint_skills.R`
checks the parts that can be checked mechanically; reviewers check the rest.
Start new skills from `framework/skill_template/`.

The standard exists because an adversarial review (24 Nov 2026) showed that a pipeline can
pass every validator while its outputs are wrong. The rules below turn each lesson from that
review into a requirement.

## 1. A skill is five things

| Part | Role |
|---|---|
| `SKILL.md` | tells an agent *when* to use the stage, *what the output may be used to claim*, and which decisions are the agent's and which are a human's |
| `scripts/run.R` | the deterministic computation (the builder) |
| `scripts/validate.R` | an independent check of the outputs (the validator) |
| `framework/formal/theory/<stage>.smt2` | the stage's proof obligations in SMT-LIB 2.6, discharged by Z3 after the validator (v0.2) |
| an entry in `contracts.yaml` | inputs, outputs (with columns), the required check ids and the required obligation ids (`formal`), enforced by the harness |

Plus at least one **failure probe** in `tests/adversarial/probes.R` that breaks the stage
on purpose and must make the run fail.

## 2. Rules for `run.R`

- R1. Reads only the inputs declared in `contracts.yaml` (raw data only via
  `spec$data$raw_path`, which the harness points at the read-only snapshot); writes only its own stage folder.
- R2. Deterministic: same inputs, same outputs. Randomness only with a seed from the spec.
- R3. Rejects configuration it does not implement (`stop()`), instead of silently doing something else.
- R4. Every transformation of data is recorded with original value, new value, rule and
  source row. Anomalies that need a decision go in a separate, shorter list.
- R5. Outputs that will be shown to people (figures, text) are produced from a data file
  that is written first, so the validator can check what is shown.

## 3. Rules for `validate.R`

- V1. **Independence.** Recompute from upstream artifacts. Never trust counts, totals or
  claims that the stage writes about itself. Conservation of totals is not correctness:
  compare per date, per group, per record.
- V2. **Derived quantities are re-derived.** If an output is a function of another output
  (R from r, a duration from r, a verdict from an interval), recompute it.
- V3. Do not reuse the stage's own code for the recomputation (a bug would be reproduced).
- V4. Every `required_checks` id from `contracts.yaml` is emitted, via `framework/validator.R`.
  An error inside a check fails that check; it never crashes the validator.
- V5. Interpretation is checked, not just numbers: wording must follow from the estimates by rule.
- V6. Use literal comparisons for identifiers and user data. Never build a regular
  expression from data.

The harness accepts a stage only with exit code 0 **and** a fresh `validation.json`
(matching nonce) whose verdict is `passed` and whose required checks are all present and passing,
**and** a fresh `formal/<stage>.json` (matching nonce) in which every required obligation got its
expected result from Z3.

## 4. Rules for formal obligations (v0.2)

- Z1. Every obligation is annotated `;; @obligation id=<id> kind=<consistency|theorem|instance|witness>`
  with a `;; @desc` line, and has exactly one `(push 1) (echo "@obligation <id>") … (check-sat) (pop 1)` block.
  `consistency` and `witness` expect `sat`; `theorem` and `instance` assert the negation and expect `unsat`.
- Z2. The first obligation of every set is `facts_consistent` (vacuity guard): if the facts were
  contradictory every `unsat` would hold trivially.
- Z3. Facts are extracted in `framework/formal/facts.R` (protected), from the most upstream
  artifact available. A stage never writes its own facts.
- Z4. Definitions that are policy (decision rule, claim licensing, packaging rules) live in the
  theory, not in R. Parameters from the spec enter as facts.
- Z5. Every id in the contract's `formal` list exists in the theory and is documented in `SKILL.md`;
  the theory has no obligation the contract does not require (lint enforces both).
- Z6. `unknown`, a timeout, a solver error or a missing result fails the stage.
- Z7. Add a `formal_*` failure probe that neutralises the validator and shows that Z3 alone
  rejects the error the obligation is about.

### 4a. Rules for semantic checks (v0.3, `framework/semantic/`)

- O1. A stage may list `semantic:` check ids in `contracts.yaml`. The first is `graph_consistent`
  (OWL 2 RL consistency guard); every other id is a node shape *with a target* in
  `framework/semantic/shapes/protocol.ttl` or `shapes/<stage>.ttl`, and every targeted shape in
  those files is required (lint enforces both). Each id is documented under `## Formal obligations`.
- O2. The knowledge graph is built by `framework/semantic/kg.py` (protected) from upstream sources;
  a stage never writes RDF about itself. New terms go in `ontology/epi.ttl` only when schema.org,
  PROV-O, SKOS or Dublin Core have none.
- O3. Do not declare an `rdfs:range` (or domain) that would let the reasoner infer the type a shape
  is meant to find; the check would then hold vacuously.
- O4. A shape with no focus nodes fails. Annotate `epi:vacuousAllowed "<reason>"` only when the
  absence of focus nodes is itself correct (e.g. no checkpoints in evaluation runs).
- O5. Add a `semantic_*` failure probe that neutralises the validator, passes Z3, and shows that
  the semantic check alone rejects the error.

## 5. Rules for `SKILL.md`

Frontmatter: `name` (= folder name), `description` (when to use it), `stage` (= contract name).
Required sections, in this order:

1. `## Purpose`
2. `## Claims this output supports`: the estimand or the exact meaning of the output, and
   what it must **not** be used to claim. Example: "growth of recorded onset-dated cases",
   not "growth of the outbreak".
3. `## Inputs and outputs`: refer to `contracts.yaml`; do not restate columns.
4. `## Method`
5. `## Assumptions`: each one testable or explicitly marked as untestable here.
6. `## Validator`: what is recomputed, listing every required check id.
7. `## Formal obligations`: the theory file and every required obligation id (v0.2).
8. `## Failure probes`: ids of probes in `tests/adversarial/probes.R` that must fail this stage.
9. `## Decisions`: which judgement calls the agent may make, which need a human.
10. `## Upgrade path`

## 6. Rules for claims

- C1. A conclusion names its estimand. The report renders text only from a structured
  results file; free-form narrative by an agent is not part of the deliverable.
- C2. Assumptions that can be checked with the data are checked and their result is shown
  (for example the share of cases with a known onset date over time).
- C3. When a diagnostic fails, the verdict is downgraded by rule (for example to
  `uncertain_observation`), not just footnoted.
- C4. Guarantees in documentation must be backed by an executable test. If no test exists,
  write "not verified".
- C5. Claims are licensed by the decision rule in `framework/formal/theory/core.smt2`; the report
  obligations prove that every claim made is licensed and that outbreak-level claims are not entailed.

## 7. Changing a skill

1. Work on a branch. 2. Keep the contract, or change `contracts.yaml` as a team decision.
3. Add or update a failure probe (and, if the change affects a guarantee, a formal obligation).
4. `Rscript framework/lint_skills.R && Rscript framework/check_requirements.R && Rscript tests/run_adversarial.R && Rscript evals/score.R`.
5. A human promotes a new evaluation baseline (`evals/score.R --promote --by "Name"`).
