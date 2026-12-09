# Calibration of the outcome handling (v0.9)

100 replicates per scenario, seeds 1000·scenario + rep, generated 2026-12-09 by `evals/calibration_adjusted.R` with the pipeline's `model_core.R` and `adjust_core.R`.

Every scenario: delay from onset to report negative binomial (mean 6 days, size 2: a long tail), about 25% of cases with an onset date, the share depending on district (A 15%, B 35%, C 40%).
The outbreaks start abruptly on day 0; the fit window starts on day 14 (a burn-in), because onsets imputed for the first reported cases can fall before day 0 and drop out. With an automatic window the model warns when this happens (see 03_model warnings).

| scenario | method | true r | mean r | bias | RMSE | 95% CI coverage | mean CI width | completeness drift | delay drift | verdict drift flag |
|---|---|---|---|---|---|---|---|---|---|---|
| growth, 25% onsets by district | complete cases, trim 10 days | 0.06 | 0.0575 | -0.0025 | 0.0048 | 0.94 | 0.0175 | 0.02 | 0.02 | 0.02 |
| growth, 25% onsets by district | impute, trim 10 days | 0.06 | 0.0569 | -0.0031 | 0.0039 | 0.86 | 0.0120 | 0.02 | 0.02 | 0.02 |
| growth, 25% onsets by district | impute + nowcast, trim 2 days | 0.06 | 0.0600 | 0.0000 | 0.0016 | 0.99 | 0.0088 | 0.01 | 0.02 | 0.02 |
| declining, 25% onsets by district | complete cases, trim 10 days | -0.04 | -0.0421 | -0.0021 | 0.0080 | 0.94 | 0.0268 | 0.01 | 0.05 | 0.01 |
| declining, 25% onsets by district | impute, trim 10 days | -0.04 | -0.0432 | -0.0032 | 0.0053 | 0.91 | 0.0199 | 0.01 | 0.05 | 0.05 |
| declining, 25% onsets by district | impute + nowcast, trim 2 days | -0.04 | -0.0410 | -0.0010 | 0.0036 | 0.97 | 0.0167 | 0.02 | 0.05 | 0.05 |
| growth, onset share rising 10% to 40% | complete cases, trim 10 days | 0.06 | 0.0707 | 0.0107 | 0.0115 | 0.22 | 0.0163 | 0.98 | 0.10 | 0.98 |
| growth, onset share rising 10% to 40% | impute, trim 10 days | 0.06 | 0.0571 | -0.0029 | 0.0037 | 0.88 | 0.0118 | 0.98 | 0.10 | 0.10 |
| growth, onset share rising 10% to 40% | impute + nowcast, trim 2 days | 0.06 | 0.0614 | 0.0014 | 0.0024 | 0.95 | 0.0087 | 1.00 | 0.10 | 0.10 |
| flat, onset share rising 10% to 40% | complete cases, trim 10 days | 0.00 | 0.0150 | 0.0150 | 0.0158 | 0.20 | 0.0211 | 0.99 | 0.05 | 0.99 |
| flat, onset share rising 10% to 40% | impute, trim 10 days | 0.00 | -0.0024 | -0.0024 | 0.0043 | 0.93 | 0.0164 | 0.99 | 0.05 | 0.05 |
| flat, onset share rising 10% to 40% | impute + nowcast, trim 2 days | 0.00 | 0.0018 | 0.0018 | 0.0035 | 0.91 | 0.0132 | 1.00 | 0.05 | 0.05 |
| growth, mean delay 4 to 10 days | complete cases, trim 10 days | 0.06 | 0.0516 | -0.0084 | 0.0095 | 0.54 | 0.0176 | 0.02 | 0.20 | 0.02 |
| growth, mean delay 4 to 10 days | impute, trim 10 days | 0.06 | 0.0512 | -0.0088 | 0.0092 | 0.22 | 0.0127 | 0.02 | 0.20 | 0.20 |
| growth, mean delay 4 to 10 days | impute + nowcast, trim 2 days | 0.06 | 0.0538 | -0.0062 | 0.0065 | 0.24 | 0.0095 | 0.01 | 0.20 | 0.20 |

Reading guide.
- Stable delay: imputation plus nowcast is unbiased with near-nominal coverage (0.91-0.99). Imputation with a 10-day trim
  keeps the truncation bias of the long delay and, being more precise, covers less (0.86-0.93): impute and nowcast together.
- Rising share with an onset date: complete cases are biased (coverage 0.20-0.22; the v0.8 pipeline then says
  `uncertain_observation`), imputation from the report date recovers r. Because missingness depends on report time, the delays
  of complete cases are a selected sample; the nowcast then over-corrects slightly (bias +0.001 to +0.002).
- Delay lengthening from 4 to 10 days: every method is biased (-0.006 to -0.009, coverage 0.22-0.54) and the delay-drift
  diagnostic fires in only 20% of runs: with 25% onset dates and delays fully observed only up to max_delay_days before the
  cutoff it has little power. This is a limit, not a guarantee: a nowcast with a time-varying delay is the next step.
- False alarms of the delay diagnostic with a stable delay: 2-5% (10% when missingness depends on report time).
- The verdict drift flag counts only the diagnostics that matter for the method (protocol rule `observation_drift_of`).
