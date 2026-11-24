# Skill standard (v0.1)

Every stage skill in this framework meets this standard. `Rscript framework/lint_skills.R`
checks the parts that can be checked mechanically; reviewers check the rest.
Start new skills from `framework/skill_template/`.

The standard exists because an adversarial review (24 Nov 2026) showed that a pipeline can
pass every validator while its outputs are wrong. The rules below turn each lesson from that
review into a requirement.

## 1. A skill is four things

| Part | Role |
|---|---|
| `SKILL.md` | tells an agent *when* to use the stage, *what the output may be used to claim*, and which decisions are the agent's and which are a human's |
| `scripts/run.R` | the deterministic computation (the builder) |
| `scripts/validate.R` | an independent check of the outputs (the validator) |
| an entry in `contracts.yaml` | inputs, outputs (with columns) and the required check ids, enforced by the harness |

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
(matching nonce) whose verdict is `passed` and whose required checks are all present and passing.

## 4. Rules for `SKILL.md`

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
7. `## Failure probes`: ids of probes in `tests/adversarial/probes.R` that must fail this stage.
8. `## Decisions`: which judgement calls the agent may make, which need a human.
9. `## Upgrade path`

## 5. Rules for claims

- C1. A conclusion names its estimand. The report renders text only from a structured
  results file; free-form narrative by an agent is not part of the deliverable.
- C2. Assumptions that can be checked with the data are checked and their result is shown
  (for example the share of cases with a known onset date over time).
- C3. When a diagnostic fails, the verdict is downgraded by rule (for example to
  `uncertain_observation`), not just footnoted.
- C4. Guarantees in documentation must be backed by an executable test. If no test exists,
  write "not verified".

## 6. Changing a skill

1. Work on a branch. 2. Keep the contract, or change `contracts.yaml` as a team decision.
3. Add or update a failure probe for the behaviour you changed.
4. `Rscript framework/lint_skills.R && Rscript tests/run_adversarial.R && Rscript evals/score.R`.
5. A human promotes a new evaluation baseline (`evals/score.R --promote --by "Name"`).
