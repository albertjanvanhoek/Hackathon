#!/usr/bin/env Rscript
# epi-model: daily incidence -> 03_model/{estimates.csv, model_fit.csv, imputations.csv,
#                                         delay_distribution.csv, model_report.json}
# Estimand: growth rate of the protocol's outcome (00_protocol/question.json) in the fit window:
# recorded cases with a known onset date (default), by onset date with missing onsets imputed and/or
# recent days nowcast, or by report date (v0.9). Interpreting it as epidemic growth or R assumes
# stable ascertainment and a stable observation process; the diagnostics below test the parts
# of the observation process these data can show (onset-date completeness, delay to report).
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
scripts <- file.path(Sys.getenv("EPI_ROOT", "."), "skills", "epi-model", "scripts")
source(file.path(scripts, "model_core.R")); source(file.path(scripts, "adjust_core.R"))
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "03_model"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
ms <- spec$model; gi <- ms$generation_interval
if (!ms$method %in% IMPLEMENTED_METHODS) stop("model.method '", ms$method, "' is not implemented")

Q <- fromJSON(file.path(run_dir, "00_protocol", "question.json"), simplifyVector = FALSE)
set <- adjustment_settings(spec)
oh <- set[c("date_basis", "missing_onset", "recent_days")]
subject <- Q$outcome$operational$subject %||% "recorded cases with a known onset date"
basis_word <- if (identical(oh$date_basis, "report")) "report" else "onset"

daily <- read.csv(file.path(run_dir, "02_analyse", "incidence_daily.csv")); daily$date <- as.Date(daily$date)
comp  <- read.csv(file.path(run_dir, "02_analyse", "completeness_weekly.csv"))
roc   <- read.csv(file.path(run_dir, "02_analyse", "report_onset_counts.csv"), colClasses = c("character", "character", "character", "numeric"))
miss  <- read.csv(file.path(run_dir, "02_analyse", "missingness.csv"), colClasses = c("character", "character", "numeric", "numeric", "numeric", "character"))
cutoff <- as.Date(spec$data$cutoff_date)
win <- if (identical(ms$fit_window, "auto")) c(min(daily$date), cutoff - ms$right_truncation_days) else as.Date(unlist(ms$fit_window))
cases <- expand_counts(roc)
D <- as.integer(set$max_delay_days)

# ---- fit: one series (nothing adjusted) or M imputed / nowcast series, pooled --------------------
a <- adjusted_growth(daily, cases, win, cutoff, set)
g <- a$pooled
f1 <- a$fits[[1]]
warnings <- character()
n_obs_in_window <- sum(daily$cases[daily$date >= win[1] & daily$date <= win[2]])
if (f1$n_days < 14) warnings <- c(warnings, sprintf("short fit window (%d days)", f1$n_days))
if (n_obs_in_window < 30) warnings <- c(warnings, sprintf("few cases in window (%d)", n_obs_in_window))
disp <- mean(vapply(a$fits, `[[`, 0, "dispersion"))
if (disp > 3) warnings <- c(warnings, sprintf("strong overdispersion (%.1f)", disp))

r1 <- a$reps[[1]]; in_w <- r1$date >= win[1] & r1$date <= win[2]
d1 <- data.frame(t = as.numeric(r1$date[in_w] - win[1]), cases = r1$cases[in_w], lp = log(r1$expected_fraction[in_w]))
half <- d1$t >= median(d1$t)
r_halves <- sapply(split(d1, half), function(d)
  tryCatch(unname(coef(glm(cases ~ t + offset(lp), family = quasipoisson, data = d))["t"]), error = function(e) NA))
if (all(!is.na(r_halves)) && abs(diff(r_halves)) > 2 * max(abs(g$r), 0.02))
  warnings <- c(warnings, "growth rate differs strongly between first and second half of the window (trend change)")

# ---- observation diagnostics and the drift rule of the protocol -----------------------------------
src <- drift_sources(oh)
ct <- completeness_trend(comp, win, ms$completeness_drift_threshold)
dt <- delay_trend(cases$onset, cases$report, win, cutoff, D, set$delay_drift_days)
observation_drift <- observation_drift_of(oh, ct$drift, dt$drift)
if (isTRUE(ct$drift) && src$completeness)
  warnings <- c(warnings, sprintf("share of cases with a known onset date changed from %.0f%% to %.0f%% over the fit window; the trend in recorded onset-dated cases may reflect changing completeness rather than transmission",
                                  100 * ct$first_prop, 100 * ct$last_prop))
if (!ct$assessable && src$completeness) warnings <- c(warnings, "onset-date completeness could not be assessed (fewer than 3 report weeks with 5+ cases)")
if (isTRUE(dt$drift) && src$delay)
  warnings <- c(warnings, sprintf("mean delay from onset to report changed by %.1f days over the fit window (p = %.3g); the trend in %s may reflect changes in reporting rather than transmission",
                                  dt$change_days, dt$p_value, subject))
if (!dt$assessable && src$delay)
  warnings <- c(warnings, sprintf("the delay from onset to report could not be checked for change (%d cases with both dates and a fully observed delay in the window)", dt$n))
if (set$impute) {
  share_imp <- a$n_missing_imputed / max(1, a$n_missing_imputed + sum(!is.na(cases$onset)))
  if (share_imp > 0.5) warnings <- c(warnings, sprintf("%.0f%% of the cases have an imputed onset date; the estimate rests on the assumption that onset dates are missing at random given report date and district",
                                                        100 * share_imp))
  sel <- miss$variable %in% c("sex", "age_band") & miss$p_value != ""
  dep <- unique(miss$variable[sel][suppressWarnings(as.numeric(miss$p_value[sel])) < 0.05])
  if (length(dep)) warnings <- c(warnings, sprintf("having an onset date depends on %s (p < 0.05), which the imputation does not condition on", paste(dep, collapse = " and ")))
  share_before <- mean(a$before) / max(1, a$n_missing_imputed)
  if (share_before > 0.01)
    warnings <- c(warnings, sprintf("about %.0f%% of imputed onsets fall before the first known onset date and are left out; near the start of an outbreak this flattens the early curve, so a fit window that starts later is safer",
                                    100 * share_before))
  widened <- a$tiers[grepl("all_cases|widened", names(a$tiers))]
  if (length(widened) && sum(widened) > 0)
    warnings <- c(warnings, sprintf("for about %d imputed onsets per imputation the donor pool had to be widened beyond the report-date window or the district",
                                    round(sum(widened) / set$M)))
}
if (set$nowcast && a$share_delay_above_D > 0.05)
  warnings <- c(warnings, sprintf("%.0f%% of the delays from onset to report exceed the maximum of %d days; the nowcast treats them as %d days",
                                  100 * a$share_delay_above_D, D, D))
p_end <- mean(vapply(a$reps, function(x) x$expected_fraction[x$date == win[2]], 0))
if (set$nowcast && p_end < 0.3)
  warnings <- c(warnings, sprintf("on the last day of the fit window only about %.0f%% of cases are expected to have been reported; the recent nowcast is uncertain", 100 * p_end))

# ---- estimates -----------------------------------------------------------------------------
du <- duration_from_r(g$r, g$lower, g$upper)
method_r <- paste0("log-linear quasi-Poisson", if (set$nowcast) " with nowcast offset" else "",
                   if (set$M > 1) sprintf(", %d imputations pooled (Rubin)", set$M) else "")
est <- data.frame(
  parameter = c("growth_rate", du$parameter, "R"),
  estimate  = c(g$r, du$estimate, R_from_r(g$r, gi$mean, gi$sd)),
  lower     = c(g$lower, du$lower, R_from_r(g$lower, gi$mean, gi$sd)),
  upper     = c(g$upper, du$upper, R_from_r(g$upper, gi$mean, gi$sd)),
  unit      = c("per day", "days", "dimensionless"),
  method    = c(method_r, "log(2) / abs(r)",
                sprintf("Wallinga-Lipsitch, gamma GI mean %.1f sd %.1f", gi$mean, gi$sd)))
write.csv(est, file.path(out, "estimates.csv"), row.names = FALSE)

# fitted curve on the scale of all cases (without the nowcast offset), pooled coefficients
X <- cbind(1, as.numeric(daily$date - win[1])); eta <- drop(X %*% g$coef); se_eta <- sqrt(rowSums((X %*% g$vcov) * X))
z <- if (is.finite(g$df)) qt(0.975, g$df) else qnorm(0.975)
adjusted <- Reduce(`+`, lapply(a$reps, function(x) x$cases / x$expected_fraction)) / set$M
write.csv(data.frame(date = format(daily$date), observed = daily$cases, adjusted = adjusted, fitted = exp(eta),
                     lower = exp(eta - z * se_eta), upper = exp(eta + z * se_eta),
                     in_window = daily$date >= win[1] & daily$date <= win[2]),
          file.path(out, "model_fit.csv"), row.names = FALSE)
imps <- do.call(rbind, lapply(a$reps, function(x) { x$date <- format(x$date); x }))
write.csv(imps, file.path(out, "imputations.csv"), row.names = FALSE)
write.csv(data.frame(delay = 0:D, cdf = a$F_full), file.path(out, "delay_distribution.csv"), row.names = FALSE)

# unadjusted fit on the same window, for comparison (sensitivity), when anything was adjusted
sens <- if (set$M > 1 || set$nowcast) {
  u <- fit_growth(daily, win)
  list(analysis = sprintf("%s, nothing imputed or nowcast, same window", if (basis_word == "onset") "cases with a known onset date" else "cases by report date"),
       r = u$r, lower = u$lower, upper = u$upper)
} else NULL

write_json(list(
  estimand = sprintf("growth rate of %s, by %s date, within the fit window", subject, basis_word),
  outcome_handling = oh, n_series = set$M,
  assumptions = c("constant exponential growth within the window",
                  "stable case ascertainment over the window",
                  if (src$completeness) "stable share of cases with a known onset date over the window",
                  if (src$delay) "stable delay from onset to report over the window",
                  if (set$impute) "onset dates missing at random given report date and district",
                  sprintf("gamma generation interval, mean %.1f, sd %.1f days (from spec)", gi$mean, gi$sd)),
  method = ms$method, fit_window = format(win), n_days = f1$n_days,
  n_cases_in_window = n_obs_in_window,
  n_cases_in_window_adjusted = sum(adjusted[daily$date >= win[1] & daily$date <= win[2]]),
  right_truncation_days = ms$right_truncation_days,
  dispersion = disp, r_first_half = unname(r_halves[1]), r_second_half = unname(r_halves[2]),
  trend_direction_uncertain = g$lower <= 0 && g$upper >= 0,
  pooling = list(M = set$M, df = if (is.finite(g$df)) g$df else "Inf", within_variance = g$within,
                 between_variance = g$between, fraction_missing_information = g$fraction_missing_info,
                 interval = if (set$M > 1) "Rubin, t with Barnard-Rubin df" else "Wald"),
  adjustment = list(settings = set[c("imputations", "max_delay_days", "donor_window_days", "min_donors", "seed", "delay_drift_days")],
                    n_missing_imputed = a$n_missing_imputed, n_donors = a$n_donors,
                    imputed_before_series = as.list(a$before), donor_pools = as.list(a$tiers / set$M),
                    share_delay_above_max = a$share_delay_above_D,
                    expected_fraction_at_window_end = p_end),
  completeness_trend = ct, delay_trend = dt,
  drift_sources = src, observation_drift = observation_drift,
  sensitivity = sens, warnings = warnings),
  file.path(out, "model_report.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
cat(sprintf("model: r = %.4f/day (%.4f to %.4f), %d series, %d warnings\n", g$r, g$lower, g$upper, set$M, length(warnings)))
