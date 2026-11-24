# Model calibration

200 replicates per scenario, seeds 1000·scenario + rep, generated 2026-11-24 by `evals/calibration.R` with the pipeline's `model_core.R`.

| scenario | true r | mean r | bias | 95% CI coverage | drift flagged | report says growing | says declining |
|---|---|---|---|---|---|---|---|
| growth (r = 0.09) | 0.09 | 0.0892 | -0.0008 | 0.93 | 0.04 | 0.95 | 0.00 |
| slow, overdispersed (r = 0.03) | 0.03 | 0.0294 | -0.0006 | 0.93 | 0.00 | 1.00 | 0.00 |
| declining (r = -0.05) | -0.05 | -0.0500 | -0.0000 | 0.94 | 0.00 | 0.00 | 1.00 |
| flat (r = 0) | 0.00 | -0.0002 | -0.0002 | 0.92 | 0.00 | 0.04 | 0.05 |
| flat, onset completeness 25% to 100% | 0.00 | 0.0251 | 0.0251 | 0.00 | 1.00 | 0.00 | 0.00 |

Reading guide: coverage should be near 0.95 when completeness is stable. In the last scenario the growth estimate is
biased by design (the trend is in the observation process, not the outbreak); what matters there is that the drift
diagnostic fires and the report does not say "growing".
