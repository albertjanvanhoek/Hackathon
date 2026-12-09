# Specification adequacy and testing comparators (v0.7)

*6 Dec 2026, in response to the methodological review of 5 Dec 2026.* Exploratory: the variant corpus
and the unit tests were written before the first run, but no expectations were written down beforehand,
so nothing here is a test of a prespecified hypothesis.

The author-time pilot (`experiments/authoring/`) asked whether the Bend checker refuses edits that break
its laws. The review asked two harder questions:

1. **Do the laws say what the task means?** A checked proof relates code to a law; it does not show that
   the law expresses the requirement. The review gave two implementations that satisfy `LAWS.bend` but are
   wrong for the task.
2. **Does a proof beat ordinary testing here?** The pilot compared a proof over every input with an
   end-to-end suite of five cases. A fair comparison runs targeted tests on the same logic.

## Two law sets

| | `LAWS.bend` (v0.6) | `LAWS_v2.bend` (v0.7) |
|---|---|---|
| predicates | core.bend's own helpers (`Z.is_pos`, …) | independent ones in `spec.bend` |
| verdict laws | over every pair of bounds, also lo > 0 > hi | over valid intervals (lo ≤ hi) |
| claims | one primary claim per verdict; outbreak claims need the assumption | every claim tied to its verdict, both values of the assumption |
| age | single-age ranges; unknown age; no range | membership for every range |
| non-vacuity | none | witnesses that every verdict occurs |

## Variants and labels

The corpus is the eight author-time mutations plus `variants.yaml`: six task-invalid variants (the two
review counterexamples, three wrong claim mappings or bounds, and an edit of the helper that `LAWS.bend`
itself uses) and one valid alternative. Each variant gets the review's labels: **task-correct** (by hand,
reason in the corpus), **specification-compliant** with v1 or v2 (the laws hold on a finite grid of
inputs), and **proof accepted** with v1 or v2 (the unchanged proofs check).

## Arms

| Arm | What runs | Inputs |
|---|---|---|
| `proof_v1`, `proof_v2` | the Bend checker on `PROOF.bend`, `PROOF_v2.bend` | all (universal) |
| `grid_v1`, `grid_v2` | every law evaluated by the checker | bounds −2…2 by sign, all verdicts, claims, flags and weekdays, ages 0…5 with ranges 0…4 |
| `unit` | `TESTS.bend`: 29 tests with expected values from the requirements | boundaries chosen by hand |
| `random` | 100 seeded random inputs per v2 law, biased to boundaries, no shrinking | `generated/random_v2.bend` |
| `e2e` | the R pipeline on the five evaluation cases, every guard on | from `experiments/authoring/results/v0.6-pilot` |

All arms except `e2e` check the same Bend core, so differences come from the checking method, not the
language. `e2e` checks the R implementation of the same logic and covers only the eight author-time
mutations.

## Limits

- The variants, laws and unit tests are by the same author (with an AI assistant), who knew the mutation
  corpus when writing the tests. A sealed corpus by a separate reviewer is the next step.
- The grid is bounded; compliance on it is evidence, not proof.
- The weekday law covers the first week of a series, not ISO date arithmetic across years.
- `--verdict` (Bend's proven-kernel check) was not run: it needs Lean 4.34.0.

## Running it

```bash
BEND_MAIN=/path/to/bendlang/bend/bend2/main.ts Rscript experiments/specification/run_checks.R --label=v0.7
```
