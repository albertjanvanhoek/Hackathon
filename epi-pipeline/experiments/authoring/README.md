# Author-time faults: what a proof-checked core adds (v0.6)

*Written 5 Dec 2026, before the experiment was run.*

The ablation experiment (`experiments/ablation/`) injects faults into a run's **outputs**: R code appended to a
stage script that corrupts what the stage just computed, or an edit to the crate. That models a bad result,
not a bad edit. This experiment adds the other kind: **mutations of the stage logic itself**, the edits an
agent makes while writing or improving a skill (a `>` that becomes `>=`, a week that starts on Sunday, a
claim made without its assumption).

Each mutation is applied to the same logic in two implementations:

| Arm | What is mutated | Guard | When it acts |
|---|---|---|---|
| run-time | the R stage script (`skills/epi-report`, `skills/epi-analyse`) | contract check, validator, Z3, OWL/SHACL, integrity (all on) | while the pipeline runs, on each of the 5 evaluation cases |
| author-time | the Bend core (`framework/bend/core.bend`) | `bend PROOF.bend` (proofs unchanged) | when the code is edited, for every input |

## The Bend core

`framework/bend/core.bend` holds the deterministic decision logic as one definition: the verdict rule
(`verdict_of`, as in `framework/formal/theory/core.smt2`), claim licensing (`licensed`), the days in a series'
first ISO week (`first_week_days`, as `monday` in `core.smt2`) and the age rule of the population (`in_age`,
as `pop_age` in `peco.smt2`). `LAWS.bend` restates the corresponding theorems (`protocol.smt2`) as laws;
`PROOF.bend` proves them, by case analysis and two lemmas on `Nat` comparison. In the Bend convention people
write `LAWS.bend` and the agent writes the code and `PROOF.bend`; here all three sit in the protected
`framework/` folder.

The core does not yet replace the R implementations: the pipeline still runs R. The experiment measures what
the core *would* catch if the logic were written once in Bend.

## Hypotheses (stated before the run)

7. The run-time guards detect a mutation only when some evaluation case reaches the mutated branch.
8. The Bend checker refuses every mutation that breaks a law, independent of the evaluation cases.
9. Mutations that the Bend checker accepts are equivalent with respect to the laws; each names a property
   the laws do not state.

(1–6 are the ablation's, `experiments/ablation/PROTOCOL.md`.)

## Outcomes

- **Bend arm**: accepted or refused; the law at which the proof fails; seconds per check.
- **Run-time arm**, per mutation and case: detected (the run does not complete), the guard that stopped it,
  and *conclusion changed, undetected* (completed with a published conclusion that differs from the
  unmutated run of the same case; the conclusion signature is the ablation's).

## What the design cannot show

- The mutations are ours. Natural edits need agent-mode runs (planned for the hackathon).
- The five evaluation cases all use the whole population (`age_years: all`) and continuous growth-rate
  estimates, so boundary branches (an interval bound exactly 0, an age range) are not reached by any case.
  That is the point of hypothesis 7, but it also means the run-time arm says nothing about specs that
  restrict age.
- A refused edit is not the end of the story: an agent would try a new proof. For the `breaks_law`
  mutations no proof exists (counterexamples in `mutations.yaml`); for an `equivalent` mutation the old
  proof may fail although a new one exists.
- The laws quantify over every value of their types, including intervals with lo > 0 > hi, which the
  pipeline never produces. A law that is stricter than the pipeline needs can refuse a harmless edit.

## Running it

```bash
# Bend: `bend` on the PATH (curl -fsSL https://bend-lang.com/install.sh | sh), or a checkout run with bun:
export BEND_MAIN=/path/to/bendlang/bend/bend2/main.ts
Rscript experiments/authoring/run_authoring.R --label=v0.6-pilot --out=experiments/authoring/results/v0.6-pilot
Rscript experiments/authoring/run_authoring.R --bend-only --check      # CI: core checks, law-breaking edits refused
```
