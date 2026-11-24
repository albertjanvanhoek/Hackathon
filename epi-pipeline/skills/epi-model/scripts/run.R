#!/usr/bin/env Rscript
# epi-model: daily incidence -> 03_model/{estimates.csv, model_fit.csv, model_report.json}
# Estimand: growth rate of RECORDED cases with a known onset date (by onset date) in the fit window.
# Interpreting it as epidemic growth or R assumes stable ascertainment and onset completeness;
# the completeness diagnostic below tests the second assumption.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
source(file.path(Sys.getenv("EPI_ROOT", "."), "skills", "epi-model", "scripts", "model_core.R"))
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "03_model"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
ms <- spec$model; gi <- ms$generation_interval
if (!ms$method %in% IMPLEMENTED_METHODS) stop("model.method '", ms$method, "' is not implemented")

daily <- read.csv(file.path(run_dir, "02_analyse", "incidence_daily.csv")); daily$date <- as.Date(daily$date)
comp  <- read.csv(file.path(run_dir, "02_analyse", "completeness_weekly.csv"))
cutoff <- as.Date(spec$data$cutoff_date)
win <- if (identical(ms$fit_window, "auto")) c(min(daily$date), cutoff - ms$right_truncation_days) else as.Date(unlist(ms$fit_window))

g <- fit_growth(daily, win)
warnings <- character()
if (nrow(g$data) < 14) warnings <- c(warnings, sprintf("short fit window (%d days)", nrow(g$data)))
if (sum(g$data$cases) < 30) warnings <- c(warnings, sprintf("few cases in window (%d)", sum(g$data$cases)))
if (g$dispersion > 3) warnings <- c(warnings, sprintf("strong overdispersion (%.1f)", g$dispersion))

half <- g$data$t >= median(g$data$t)
r_halves <- sapply(split(g$data, half), function(d)
  tryCatch(unname(coef(glm(cases ~ t, family = quasipoisson, data = d))["t"]), error = function(e) NA))
if (all(!is.na(r_halves)) && abs(diff(r_halves)) > 2 * max(abs(g$r), 0.02))
  warnings <- c(warnings, "growth rate differs strongly between first and second half of the window (trend change)")

ct <- completeness_trend(comp, win, ms$completeness_drift_threshold)
if (isTRUE(ct$drift))
  warnings <- c(warnings, sprintf("share of cases with a known onset date changed from %.0f%% to %.0f%% over the fit window; the trend in recorded onset-dated cases may reflect changing completeness rather than transmission",
                                  100 * ct$first_prop, 100 * ct$last_prop))
if (!ct$assessable) warnings <- c(warnings, "onset-date completeness could not be assessed (fewer than 3 report weeks with 5+ cases)")

du <- duration_from_r(g$r, g$lower, g$upper)
est <- data.frame(
  parameter = c("growth_rate", du$parameter, "R"),
  estimate  = c(g$r, du$estimate, R_from_r(g$r, gi$mean, gi$sd)),
  lower     = c(g$lower, du$lower, R_from_r(g$lower, gi$mean, gi$sd)),
  upper     = c(g$upper, du$upper, R_from_r(g$upper, gi$mean, gi$sd)),
  unit      = c("per day", "days", "dimensionless"),
  method    = c("log-linear quasi-Poisson", "log(2) / abs(r)",
                sprintf("Wallinga-Lipsitch, gamma GI mean %.1f sd %.1f", gi$mean, gi$sd)))
write.csv(est, file.path(out, "estimates.csv"), row.names = FALSE)

nd <- data.frame(t = as.numeric(daily$date - win[1]))
pr <- predict(g$fit, newdata = nd, type = "link", se.fit = TRUE); z <- qnorm(0.975)
write.csv(data.frame(date = format(daily$date), observed = daily$cases, fitted = exp(pr$fit),
                     lower = exp(pr$fit - z * pr$se.fit), upper = exp(pr$fit + z * pr$se.fit),
                     in_window = g$in_window),
          file.path(out, "model_fit.csv"), row.names = FALSE)

write_json(list(
  estimand = "growth rate of recorded cases with a known onset date, by onset date, within the fit window",
  assumptions = c("constant exponential growth within the window",
                  "stable case ascertainment over the window",
                  "stable share of cases with a known onset date over the window",
                  sprintf("gamma generation interval, mean %.1f, sd %.1f days (from spec)", gi$mean, gi$sd)),
  method = ms$method, fit_window = format(win), n_days = nrow(g$data),
  n_cases_in_window = sum(g$data$cases), right_truncation_days = ms$right_truncation_days,
  dispersion = g$dispersion, r_first_half = unname(r_halves[1]), r_second_half = unname(r_halves[2]),
  trend_direction_uncertain = g$lower <= 0 && g$upper >= 0,
  completeness_trend = ct, warnings = warnings),
  file.path(out, "model_report.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(sprintf("model: r = %.4f/day (%.4f to %.4f), %d warnings\n", g$r, g$lower, g$upper, length(warnings)))
