# Author-time fault experiment: v0.6-pilot

8 mutations; run-time arm on 5 evaluation cases with every guard on; Bend arm on `framework/bend/`. Corpus: `experiments/authoring/mutations.yaml`.

| mutation | law effect | Bend checker | run-time: detected | caught by | conclusion changed, undetected |
| --- | --- | --- | --- | --- | --- |
| control | control | accepted | 0 / 5 |  | 0 |
| lower_bound_inclusive | breaks_law | refused (Laws.growing_iff_lower_positive) | 0 / 5 |  | 0 |
| upper_bound_inclusive | breaks_law | refused (Laws.declining_iff_upper_negative) | 0 / 5 |  | 0 |
| drift_ignored | breaks_law | refused (Laws.drift_overrides) | 1 / 5 | validator | 0 |
| week_starts_sunday | breaks_law | refused (Laws.first_week_ends_on_sunday) | 5 / 5 | validator | 0 |
| age_upper_exclusive | breaks_law | refused (Laws.range_bounds_inclusive) | 0 / 5 |  | 0 |
| outbreak_claim_unlicensed | breaks_law | refused (Laws.outbreak_up_needs_ascertainment) | 3 / 5 | validator | 0 |
| branch_order_swapped | equivalent | refused (Laws.growing_iff_lower_positive) | 0 / 5 |  | 0 |
| conjunction_commuted | equivalent | accepted | 0 / 5 |  | 0 |

## Run-time arm per case

Cell: guard that stopped the run (V validator, Z Z3, S semantic, C contract, I integrity, x crash); `·` completed with the control's conclusion; **!!** completed with a different conclusion.

| mutation | clean_growth | messy_growth | declining | completeness_drift | overdispersed_slow |
| --- | --- | --- | --- | --- | --- |
| control | · | · | · | · | · |
| lower_bound_inclusive | · | · | · | · | · |
| upper_bound_inclusive | · | · | · | · | · |
| drift_ignored | · | · | · | V | · |
| week_starts_sunday | V | V | V | V | V |
| age_upper_exclusive | · | · | · | · | · |
| outbreak_claim_unlicensed | V | V | · | · | V |
| branch_order_swapped | · | · | · | · | · |
| conjunction_commuted | · | · | · | · | · |

Bend checker: 0.2 s per check on average; pipeline: 13.8 s per run on average.
