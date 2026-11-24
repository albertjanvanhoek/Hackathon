#!/usr/bin/env Rscript
# Multi-seed calibration of the model stage, using the SAME core functions the pipeline runs
# (skills/epi-model/scripts/model_core.R). Fixed seed protocol: seed = 1000 * scenario + rep.
#
#   Rscript evals/calibration.R [--reps=200]
#
# Writes evals/calibration.md and evals/calibration.csv: bias and 95% interval coverage of r,
# how often the completeness-drift diagnostic fires, and how often the report would say
# "growing" (r lower bound > 0 and no drift).
suppressPackageStartupMessages({ library(yaml) })
source("skills/epi-model/scripts/model_core.R")
args <- commandArgs(trailingOnly = TRUE)
reps <- as.integer(sub("^--reps=", "", c(grep("^--reps=", args, value = TRUE), "--reps=200")[1]))
spec <- read_yaml("specs/example_outbreak.yaml")
trunc <- spec$model$right_truncation_days; thr <- spec$model$completeness_drift_threshold

scenarios <- list(
  list(name = "growth (r = 0.09)",            r = 0.09,  lambda0 = 1,  days = 45, nb = Inf, comp = c(0.95, 0.95)),
  list(name = "slow, overdispersed (r = 0.03)", r = 0.03, lambda0 = 8,  days = 60, nb = 5,   comp = c(0.95, 0.95)),
  list(name = "declining (r = -0.05)",        r = -0.05, lambda0 = 60, days = 50, nb = Inf, comp = c(0.95, 0.95)),
  list(name = "flat (r = 0)",                 r = 0,     lambda0 = 20, days = 50, nb = Inf, comp = c(0.95, 0.95)),
  list(name = "flat, onset completeness 25% to 100%", r = 0, lambda0 = 20, days = 50, nb = Inf, comp = c(0.25, 1)))

one_rep <- function(sc, seed) {
  set.seed(seed)
  start <- as.Date("2026-01-05"); t <- 0:(sc$days - 1); mu <- sc$lambda0 * exp(sc$r * t)
  n_day <- if (is.finite(sc$nb)) rnbinom(sc$days, mu = mu, size = sc$nb) else rpois(sc$days, mu)
  onset <- rep(start + t, n_day); report <- onset + rpois(length(onset), 3)
  cutoff <- start + sc$days - 1
  keep <- report <= cutoff; onset <- onset[keep]; report <- report[keep]
  p_with <- sc$comp[1] + diff(sc$comp) * as.numeric(report - start) / (sc$days - 1)
  has_onset <- runif(length(onset)) < p_with
  on <- onset[has_onset]
  days <- seq(min(on), cutoff, by = "day")
  daily <- data.frame(date = days, cases = as.integer(table(factor(as.character(on), levels = as.character(days)))))
  wk <- report - (as.integer(format(report, "%u")) - 1L)
  comp <- aggregate(cbind(n_cases = 1L, n_with_onset = as.integer(has_onset)) ~ report_week_start,
                    data = data.frame(report_week_start = wk, has_onset), FUN = sum)
  win <- c(min(daily$date), cutoff - trunc)
  g <- fit_growth(daily, win); ct <- completeness_trend(comp, win, thr)
  c(r = g$r, lower = g$lower, upper = g$upper, drift = isTRUE(ct$drift))
}

rows <- do.call(rbind, lapply(seq_along(scenarios), function(i) {
  sc <- scenarios[[i]]
  x <- t(vapply(seq_len(reps), function(k) one_rep(sc, 1000 * i + k), numeric(4)))
  data.frame(scenario = sc$name, true_r = sc$r, reps = reps,
             mean_r = mean(x[, "r"]), bias = mean(x[, "r"]) - sc$r,
             coverage = mean(x[, "lower"] <= sc$r & sc$r <= x[, "upper"]),
             drift_rate = mean(x[, "drift"]),
             says_growing = mean(x[, "lower"] > 0 & !x[, "drift"]),
             says_declining = mean(x[, "upper"] < 0 & !x[, "drift"]))
}))
write.csv(rows, "evals/calibration.csv", row.names = FALSE)
f <- function(x, d = 3) formatC(x, format = "f", digits = d)
md <- c("# Model calibration", "",
  sprintf("%d replicates per scenario, seeds 1000·scenario + rep, generated %s by `evals/calibration.R` with the pipeline's `model_core.R`.",
          reps, format(Sys.time(), "%Y-%m-%d")), "",
  "| scenario | true r | mean r | bias | 95% CI coverage | drift flagged | report says growing | says declining |",
  "|---|---|---|---|---|---|---|---|",
  sprintf("| %s | %s | %s | %s | %s | %s | %s | %s |", rows$scenario, f(rows$true_r, 2), f(rows$mean_r, 4), f(rows$bias, 4),
          f(rows$coverage, 2), f(rows$drift_rate, 2), f(rows$says_growing, 2), f(rows$says_declining, 2)), "",
  "Reading guide: coverage should be near 0.95 when completeness is stable. In the last scenario the growth estimate is",
  "biased by design (the trend is in the observation process, not the outbreak); what matters there is that the drift",
  "diagnostic fires and the report does not say \"growing\".")
writeLines(md, "evals/calibration.md"); cat(md, sep = "\n")
