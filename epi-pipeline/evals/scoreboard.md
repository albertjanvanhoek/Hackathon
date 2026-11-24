# Scoreboard

Run 2026-11-24 14:19 · v0 baseline · **37 / 40 criteria passed** (92%)

| criterion | clean_growth | declining | messy_growth | overdispersed_slow |
|---| --- | --- | --- | --- |
| pipeline_completes | ✅ | ✅ | ✅ | ✅ |
| case_count_exact | ✅ | ✅ | ✅ | ✅ |
| onset_dates_correct | ✅ | ✅ | ✅ | ✅ |
| bad_onsets_removed | ✅ | ✅ | ✅ | ✅ |
| sex_correct | ✅ | ✅ | ✅ | ✅ |
| age_correct | ✅ | ✅ | ✅ | ✅ |
| district_correct | ✅ | ✅ | ✅ | ✅ |
| growth_rate_in_ci | ✅ | ✅ | ❌ | ✅ |
| growth_rate_close | ✅ | ✅ | ❌ | ✅ |
| R_in_ci | ✅ | ✅ | ❌ | ✅ |

## Metrics

| case | cases Δ | onset acc. | bad onsets removed | sex acc. | age acc. | district acc. | r true | r est. | R true | R est. |
|---|---|---|---|---|---|---|---|---|---|---|
| clean_growth | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 0.070 | 0.073 | 1.41 | 1.42 |
| declining | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | -0.050 | -0.052 | 0.77 | 0.77 |
| messy_growth | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 0.090 | 0.105 | 1.54 | 1.65 |
| overdispersed_slow | 0 | 1.000 | 1.000 | 1.000 | 1.000 | 1.000 | 0.030 | 0.029 | 1.16 | 1.16 |

Criteria are defined in `evals/score.R`. Each failing cell is a concrete improvement target.
