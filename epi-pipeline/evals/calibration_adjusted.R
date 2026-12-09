#!/usr/bin/env Rscript
# Multi-seed calibration of the v0.9 outcome handling (missing onset dates, reporting delay), using the
# SAME functions the pipeline runs (skills/epi-model/scripts/model_core.R and adjust_core.R).
# Fixed seed protocol: seed = 1000 * scenario + rep.
#
#   Rscript evals/calibration_adjusted.R [--reps=100]
#
# Each scenario is analysed three ways: complete cases with the last days trimmed (v0.8), onsets imputed
# with the last days trimmed, onsets imputed and recent days nowcast. Writes evals/calibration_adjusted.md
# and .csv: bias, RMSE and 95% interval coverage of r, and how often each drift diagnostic fires.
suppressPackageStartupMessages({ library(yaml) })
source("skills/epi-model/scripts/model_core.R"); source("skills/epi-model/scripts/adjust_core.R")
args <- commandArgs(trailingOnly = TRUE)
reps <- as.integer(sub("^--reps=", "", c(grep("^--reps=", args, value = TRUE), "--reps=100")[1]))
thr <- 0.10
# The simulated outbreaks start abruptly on day 0. Onsets imputed for cases reported in the first days
# can fall before day 0, where no true onset lies, and drop out: an edge effect of the simulation (real
# surveillance usually starts mid-epidemic). The fit window therefore starts after a burn-in.
BURN_IN <- 14

# delay: negative binomial, mean 6 days, size 2 (long tail); share with an onset date depends on district
scenarios <- list(
  list(name = "growth, 25% onsets by district", r = 0.06, lambda0 = 3, days = 70, share = 0.25, comp_drift = FALSE, delay_drift = FALSE),
  list(name = "declining, 25% onsets by district", r = -0.04, lambda0 = 80, days = 60, share = 0.25, comp_drift = FALSE, delay_drift = FALSE),
  list(name = "growth, onset share rising 10% to 40%", r = 0.06, lambda0 = 3, days = 70, share = 0.25, comp_drift = TRUE, delay_drift = FALSE),
  list(name = "flat, onset share rising 10% to 40%", r = 0, lambda0 = 30, days = 60, share = 0.25, comp_drift = TRUE, delay_drift = FALSE),
  list(name = "growth, mean delay 4 to 10 days", r = 0.06, lambda0 = 3, days = 70, share = 0.25, comp_drift = FALSE, delay_drift = TRUE))
methods <- list(
  list(name = "complete cases, trim 10 days", missing_onset = "exclude", recent_days = "trim", trunc = 10),
  list(name = "impute, trim 10 days",         missing_onset = "impute",  recent_days = "trim", trunc = 10),
  list(name = "impute + nowcast, trim 2 days", missing_onset = "impute", recent_days = "nowcast", trunc = 2))

simulate <- function(sc, seed) {
  set.seed(seed); start <- as.Date("2026-03-01"); t <- 0:(sc$days - 1)
  n <- rpois(sc$days, sc$lambda0 * exp(sc$r * t)); onset <- rep(start + t, n)
  mu <- if (sc$delay_drift) 4 + 6 * as.numeric(onset - start) / (sc$days - 1) else 6
  report <- onset + rnbinom(length(onset), mu = mu, size = 2)
  cutoff <- start + sc$days - 1; keep <- report <= cutoff; onset <- onset[keep]; report <- report[keep]
  district <- sample(c("A", "B", "C"), length(onset), TRUE, c(.5, .3, .2))
  p <- sc$share * c(A = 0.6, B = 1.4, C = 1.6)[district]
  if (sc$comp_drift) p <- p * (0.4 + 1.2 * as.numeric(report - start) / (sc$days - 1))
  has <- runif(length(onset)) < pmin(p, 1)
  list(cases = data.frame(onset = as.Date(ifelse(has, onset, NA)), report = report, district = district), cutoff = cutoff)
}
analyse <- function(s, me) {
  kn <- s$cases$onset[!is.na(s$cases$onset)]; dates <- seq(min(kn), s$cutoff, by = "day")
  series <- data.frame(date = dates, cases = as.integer(table(factor(as.character(kn), levels = as.character(dates)))))
  oh <- list(date_basis = "onset", missing_onset = me$missing_onset, recent_days = me$recent_days)
  set <- c(oh, ADJ_DEFAULTS); set$impute <- me$missing_onset == "impute"; set$nowcast <- me$recent_days == "nowcast"
  set$M <- if (set$impute || set$nowcast) ADJ_DEFAULTS$imputations else 1L
  win <- c(dates[1] + BURN_IN, s$cutoff - me$trunc)   # explicit fit window after a burn-in (see the reading guide)
  a <- adjusted_growth(series, s$cases, win, s$cutoff, set)
  comp <- local({   # onset completeness by report week, as in 02_analyse
    w <- s$cases$report - (as.integer(format(s$cases$report, "%u")) - 1L)
    d <- aggregate(cbind(n_cases = 1L, n_with_onset = as.integer(!is.na(s$cases$onset))) ~ report_week_start,
                   data = data.frame(report_week_start = w, onset = s$cases$onset), FUN = sum)
    d$report_week_start <- format(d$report_week_start); d })
  ct <- completeness_trend(comp, win, thr)
  dt <- delay_trend(s$cases$onset, s$cases$report, win, s$cutoff, set$max_delay_days, set$delay_drift_days)
  c(r = a$pooled$r, lo = a$pooled$lower, hi = a$pooled$upper, comp_drift = isTRUE(ct$drift), delay_drift = isTRUE(dt$drift),
    obs_drift = observation_drift_of(oh, ct$drift, dt$drift))
}
rows <- list()
for (i in seq_along(scenarios)) {
  sc <- scenarios[[i]]
  sims <- lapply(seq_len(reps), function(k) simulate(sc, 1000 * i + k))
  for (me in methods) {
    res <- t(vapply(sims, analyse, numeric(6), me = me))
    rows[[length(rows) + 1]] <- data.frame(scenario = sc$name, method = me$name, true_r = sc$r, mean_r = mean(res[, "r"]),
      bias = mean(res[, "r"]) - sc$r, rmse = sqrt(mean((res[, "r"] - sc$r)^2)),
      coverage = mean(res[, "lo"] <= sc$r & res[, "hi"] >= sc$r), mean_width = mean(res[, "hi"] - res[, "lo"]),
      completeness_drift = mean(res[, "comp_drift"]), delay_drift = mean(res[, "delay_drift"]), verdict_drift = mean(res[, "obs_drift"]))
    cat(sprintf("%-40s %-30s bias %+.4f  coverage %.2f\n", sc$name, me$name, tail(rows, 1)[[1]]$bias, tail(rows, 1)[[1]]$coverage))
  }
}
tab <- do.call(rbind, rows)
write.csv(tab, "evals/calibration_adjusted.csv", row.names = FALSE)
f <- function(x, d = 4) formatC(x, format = "f", digits = d)
writeLines(c("# Calibration of the outcome handling (v0.9)", "",
  sprintf("%d replicates per scenario, seeds 1000·scenario + rep, generated %s by `evals/calibration_adjusted.R` with the pipeline's `model_core.R` and `adjust_core.R`.",
          reps, format(Sys.Date())), "",
  "Every scenario: delay from onset to report negative binomial (mean 6 days, size 2: a long tail), about 25% of cases with an onset date, the share depending on district (A 15%, B 35%, C 40%).",
  sprintf("The outbreaks start abruptly on day 0; the fit window starts on day %d (a burn-in), because onsets imputed for the first reported cases can fall before day 0 and drop out. With an automatic window the model warns when this happens (see 03_model warnings).", BURN_IN), "",
  "| scenario | method | true r | mean r | bias | RMSE | 95% CI coverage | mean CI width | completeness drift | delay drift | verdict drift flag |",
  "|---|---|---|---|---|---|---|---|---|---|---|",
  sprintf("| %s | %s | %s | %s | %s | %s | %s | %s | %s | %s | %s |", tab$scenario, tab$method, f(tab$true_r, 2), f(tab$mean_r), f(tab$bias),
          f(tab$rmse), f(tab$coverage, 2), f(tab$mean_width), f(tab$completeness_drift, 2), f(tab$delay_drift, 2), f(tab$verdict_drift, 2)), "",
  "Reading guide (written for the 2026-12-09 run; check it against the numbers above when you rerun).",
  "- Stable delay: imputation plus nowcast is unbiased with near-nominal coverage (0.91-0.99). Imputation with a 10-day trim",
  "  keeps the truncation bias of the long delay and, being more precise, covers less (0.86-0.93): impute and nowcast together.",
  "- Rising share with an onset date: complete cases are biased (coverage 0.20-0.22; the v0.8 pipeline then says",
  "  `uncertain_observation`), imputation from the report date recovers r. Because missingness depends on report time, the delays",
  "  of complete cases are a selected sample; the nowcast then over-corrects slightly (bias +0.001 to +0.002).",
  "- Delay lengthening from 4 to 10 days: every method is biased (-0.006 to -0.009, coverage 0.22-0.54) and the delay-drift",
  "  diagnostic fires in only 20% of runs: with 25% onset dates and delays fully observed only up to max_delay_days before the",
  "  cutoff it has little power. This is a limit, not a guarantee: a nowcast with a time-varying delay is the next step.",
  "- False alarms of the delay diagnostic with a stable delay: 2-5% (10% when missingness depends on report time).",
  "- The verdict drift flag counts only the diagnostics that matter for the method (protocol rule `observation_drift_of`)."),
  "evals/calibration_adjusted.md")
cat("wrote evals/calibration_adjusted.md and .csv\n")
