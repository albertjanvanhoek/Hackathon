# Specification adequacy and testing comparators: v0.7

Labels per variant: *task-correct* by hand (corpus); *compliant vN* = satisfies the vN laws on the finite grid; *proof vN* = the unchanged vN proofs are accepted. Comparator columns: `caught` = the arm rejects the variant.

| variant | kind | task-correct | compliant v1 | proof v1 | compliant v2 | proof v2 | unit tests | random | e2e (R, 5 cases) |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| control | control | yes | yes | yes | yes | yes | · | · | 0/5 |
| lower_bound_inclusive | law_breaking | no | no | no | no | no | caught | caught | 0/5 |
| upper_bound_inclusive | law_breaking | no | no | no | no | no | caught | caught | 0/5 |
| drift_ignored | law_breaking | no | no | no | no | no | caught | caught | 1/5 |
| week_starts_sunday | law_breaking | no | no | no | no | no | caught | caught | 5/5 |
| age_upper_exclusive | law_breaking | no | no | no | no | no | caught | caught | 0/5 |
| outbreak_claim_unlicensed | law_breaking | no | no | no | no | no | caught | caught | 3/5 |
| branch_order_swapped | valid_alternative | yes | no | no | yes | yes | · | · | 0/5 |
| conjunction_commuted | valid_alternative | yes | yes | yes | yes | yes | · | · | 0/5 |
| age_any_known_in_range | task_invalid | no | yes | no | no | no | caught | caught | - |
| claims_up_down_swapped | task_invalid | no | yes | yes | no | no | caught | caught | - |
| outbreak_up_on_declining | task_invalid | no | yes | yes | no | no | caught | caught | - |
| unsure_reporting_swapped | task_invalid | no | yes | yes | no | no | caught | caught | - |
| age_lower_bound_ignored | task_invalid | no | yes | no | no | no | caught | caught | - |
| is_pos_includes_zero | task_invalid | no | yes | yes | no | no | caught | caught | - |
| age_conjunction_commuted | valid_alternative | yes | yes | yes | yes | no | · | · | - |

Task-invalid variants (12): accepted by proof v1 4, compliant with v1 6; accepted by proof v2 0, compliant with v2 0; missed by unit tests 0, by random tests 0.
Task-correct variants other than the control (3): refused by proof v1 1, by proof v2 1; non-compliant with v1 1, with v2 0; flagged by unit tests 0, by random tests 0.

Seconds per check (median): proof_v1 0.17, proof_v2 0.17, grid_v1 0.18, grid_v2 0.18, unit 0.17, random 0.21.
