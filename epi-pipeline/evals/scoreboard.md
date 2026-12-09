# Scoreboard

Run 2026-11-26 11:26 · v0.2 formal PECO + RO-Crate · **54 / 57 criteria passed** · baseline: none accepted yet

| criterion | clean_growth | messy_growth | overdispersed_slow | declining | completeness_drift |
|---| --- | --- | --- | --- | --- |
| pipeline_completes | ✅ | ✅ | ✅ | ✅ | ✅ |
| case_count_exact | ✅ | ✅ | ✅ | ✅ | ✅ |
| onset_dates_correct | ✅ | ✅ | ✅ | ✅ | ✅ |
| bad_onsets_removed | ✅ | ✅ | ✅ | ✅ | ✅ |
| sex_correct | ✅ | ✅ | ✅ | ✅ | ✅ |
| age_correct | ✅ | ✅ | ✅ | ✅ | ✅ |
| district_correct | ✅ | ✅ | ✅ | ✅ | ✅ |
| growth_rate_in_ci | ✅ | ❌ | ✅ | ✅ | – |
| growth_rate_close | ✅ | ❌ | ✅ | ✅ | – |
| R_in_ci | ✅ | ❌ | ✅ | ✅ | – |
| no_false_drift | ✅ | ✅ | ✅ | ✅ | – |
| verdict_matches_truth | ✅ | ✅ | ✅ | ✅ | ✅ |
| drift_flagged | – | – | – | – | ✅ |

## Metrics

| case | verdict | drift | cases Δ | onset acc. | r true | r est. | R true | R est. |
|---|---|---|---|---|---|---|---|---|
| clean_growth | growing | FALSE | 0 | 1.000 | 0.070 | 0.073 | 1.41 | 1.42 |
| messy_growth | growing | FALSE | 0 | 1.000 | 0.090 | 0.105 | 1.54 | 1.65 |
| overdispersed_slow | growing | FALSE | 0 | 1.000 | 0.030 | 0.029 | 1.16 | 1.16 |
| declining | declining | FALSE | 0 | 1.000 | -0.050 | -0.052 | 0.77 | 0.77 |
| completeness_drift | uncertain_observation | TRUE | 0 | 1.000 | 0.000 | 0.031 | 1.00 | 1.17 |

Single-draw criteria; see `evals/calibration.md` for multi-seed bias and coverage. Criteria: `evals/score.R`; required set: `evals/expected.yaml`.
