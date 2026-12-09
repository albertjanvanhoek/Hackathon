# Adjustment functions for epi-model (v0.9): missing onset dates and reporting delay.
# Sourced by run.R and by evals/calibration_adjusted.R, so calibration tests the code that runs.
# Base R only. The stage validator re-implements the pooling and the delay distribution
# independently and does not source this file.
#
# Three steps, each switched on by the protocol (question.outcome), never by the data:
#   1. impute   missing onset dates from the report date: backward delays (report - onset) are drawn
#               from cases with both dates and a similar report date (same district when enough donors)
#   2. nowcast  the most recent onset days: the share of cases with onset t already reported by the
#               cutoff, F(cutoff - t), is estimated from the reporting triangle (reverse-time / chain
#               ladder) and enters the growth model as an offset log F
#   3. pool     the growth rate over M imputations (approximate Bayesian bootstrap of the donors, so
#               the uncertainty of the delay distribution is carried too) with Rubin's rules
# Without imputation and nowcast there is one series, offset 0, and the result equals the plain fit.

ADJ_DEFAULTS <- list(imputations = 20L, max_delay_days = 28L, donor_window_days = 7L, min_donors = 10L,
                     seed = 1L, delay_drift_days = 2)
ADJ_MIN_FRACTION <- 0.01      # expected fractions are floored here so that log F stays finite

`%||%` <- function(a, b) if (is.null(a)) b else a

# The outcome handling of the question with defaults (an absent field means the v0.8 behaviour).
outcome_handling <- function(spec) {
  o <- spec$question$outcome %||% list()
  list(date_basis = o$date_basis %||% "onset", missing_onset = o$missing_onset %||% "exclude",
       recent_days = o$recent_days %||% "trim")
}
adjustment_settings <- function(spec) {
  a <- spec$model$adjustment %||% list()
  s <- ADJ_DEFAULTS
  for (k in names(a)) s[[k]] <- a[[k]]
  oh <- outcome_handling(spec)
  s$impute <- identical(oh$missing_onset, "impute")
  s$nowcast <- identical(oh$recent_days, "nowcast")
  s$M <- if (s$impute || s$nowcast) as.integer(s$imputations) else 1L
  c(oh, s)
}
# Which observation diagnostics can bias the estimate under this handling (fixed in the protocol):
# onset-date completeness matters only when cases without an onset date are left out; the delay
# from onset to report matters whenever the method relies on it (imputation, nowcast) or the
# outcome is counted by report date.
drift_sources <- function(oh) list(
  completeness = identical(oh$date_basis, "onset") && identical(oh$missing_onset, "exclude"),
  delay = identical(oh$date_basis, "report") || identical(oh$missing_onset, "impute") || identical(oh$recent_days, "nowcast"))
observation_drift_of <- function(oh, completeness_drift, delay_drift) {
  s <- drift_sources(oh)
  (s$completeness && isTRUE(completeness_drift)) || (s$delay && isTRUE(delay_drift))
}

# 02_analyse/report_onset_counts.csv -> one row per case (dates as Date, NA when unknown)
expand_counts <- function(roc) {
  roc <- roc[roc$cases > 0, ]
  i <- rep(seq_len(nrow(roc)), roc$cases)
  d <- function(x) as.Date(ifelse(x == "" | is.na(x), NA, x))
  data.frame(onset = d(roc$date_onset)[i], report = d(roc$date_report)[i], district = roc$district[i],
             stringsAsFactors = FALSE)
}

# Draw an onset date for every case in `missing` (report, district) from `donors` (onset, report,
# district; delay >= 0). Donor pool: report date within +-h days, same district if it has at least
# min_donors such cases, otherwise all districts; h doubles until min_donors are found.
impute_onsets <- function(missing, donors, h, min_donors) {
  n <- nrow(missing); onset <- rep(as.Date(NA), n); tier <- character(n)
  if (!n) return(list(onset = onset, tier = tier))
  if (!nrow(donors)) stop("no case has both an onset and a report date: missing onset dates cannot be imputed")
  delay <- as.integer(donors$report - donors$onset); drep <- as.integer(donors$report)
  key <- paste(as.integer(missing$report), missing$district)
  for (k in unique(key)) {
    idx <- which(key == k); r <- as.integer(missing$report[idx[1]]); dist <- missing$district[idx[1]]
    hh <- h; pool <- integer(); t <- ""
    repeat {
      near <- abs(drep - r) <= hh
      same <- which(near & donors$district == dist)
      if (length(same) >= min_donors) { pool <- same; t <- "district"; break }
      if (sum(near) >= min_donors) { pool <- which(near); t <- "all_districts"; break }
      if (hh > diff(range(drep)) + abs(r - mean(range(drep)))) { pool <- seq_along(drep); t <- "all_cases"; break }
      hh <- hh * 2
    }
    onset[idx] <- as.Date(r - delay[pool[sample.int(length(pool), length(idx), replace = TRUE)]])
    tier[idx] <- if (hh == h) t else paste0(t, "_widened")
  }
  list(onset = onset, tier = tier)
}

# Cumulative delay distribution F(0..D) from (onset, report) pairs, corrected for right truncation
# at the cutoff by the reverse-time (chain-ladder) estimator: F(k)/F(k+1) is the share reported
# within k days among cases reported within k+1 days, over onset days o with o + k + 1 <= cutoff.
# Delays above D count as D (F(D) = 1 by definition; the share above D is reported separately).
delay_cdf <- function(onset, report, cutoff, D) {
  ok <- !is.na(onset) & !is.na(report) & report >= onset
  o <- as.integer(onset[ok]); d <- pmin(as.integer(report[ok] - onset[ok]), D); C <- as.integer(cutoff)
  F <- numeric(D + 1); F[D + 1] <- 1
  for (k in (D - 1):0) {
    use <- o + k + 1 <= C
    den <- sum(d[use] <= k + 1); num <- sum(d[use] <= k)
    F[k + 1] <- F[k + 2] * (if (den > 0) num / den else 1)
  }
  pmax(F, ADJ_MIN_FRACTION)
}
expected_fraction <- function(dates, cutoff, F) {
  D <- length(F) - 1L
  F[pmin(as.integer(cutoff - dates), D) + 1L]
}

# Growth fit on one series with offset log(p) (p = 1: the plain log-linear quasi-Poisson fit).
fit_growth_offset <- function(dates, cases, p, win) {
  in_win <- dates >= win[1] & dates <= win[2]
  d <- data.frame(t = as.numeric(dates[in_win] - win[1]), cases = cases[in_win], lp = log(p[in_win]))
  fit <- glm(cases ~ t + offset(lp), family = quasipoisson(link = "log"), data = d)
  list(fit = fit, coef = coef(fit), vcov = vcov(fit), r = unname(coef(fit)["t"]),
       se = sqrt(vcov(fit)["t", "t"]), dispersion = summary(fit)$dispersion, n_days = nrow(d),
       n_cases = sum(d$cases), df_com = nrow(d) - 2, in_window = in_win)
}

# Rubin's rules with the Barnard-Rubin degrees of freedom. M = 1: the single fit with a Wald
# (normal) interval, so the unadjusted analysis is reproduced exactly.
pool_rubin <- function(fits, level = 0.95) {
  M <- length(fits)
  coefs <- do.call(rbind, lapply(fits, `[[`, "coef"))
  qbar <- colMeans(coefs)
  W <- Reduce(`+`, lapply(fits, `[[`, "vcov")) / M
  B <- if (M > 1) stats::cov(coefs) else W * 0
  Tm <- W + (1 + 1 / M) * B
  r <- unname(qbar["t"]); se <- sqrt(Tm["t", "t"])
  if (M == 1) { q <- qnorm(1 - (1 - level) / 2); df <- Inf } else {
    lambda <- min(1, (1 + 1 / M) * B["t", "t"] / Tm["t", "t"])
    dfc <- fits[[1]]$df_com
    v_old <- if (lambda > 0) (M - 1) / lambda^2 else Inf
    v_obs <- (dfc + 1) / (dfc + 3) * dfc * (1 - lambda)
    df <- 1 / (1 / v_old + 1 / v_obs)
    q <- qt(1 - (1 - level) / 2, df)
  }
  list(r = r, se = se, lower = r - q * se, upper = r + q * se, df = df, coef = qbar, vcov = Tm,
       within = W["t", "t"], between = B["t", "t"], fraction_missing_info = if (M > 1) (1 + 1 / M) * B["t", "t"] / Tm["t", "t"] else 0)
}

# Does the delay from onset to report change over the fit window? Cases with both dates, onset in
# [window start, cutoff - D] (fully observed delays), log-linear trend of the mean delay on the onset day.
delay_trend <- function(onset, report, win, cutoff, D, threshold) {
  ok <- !is.na(onset) & !is.na(report) & report >= onset & onset >= win[1] & onset <= min(win[2], cutoff - D)
  n <- sum(ok)
  if (n < 20 || length(unique(onset[ok])) < 7) return(list(assessable = FALSE, n = n, drift = FALSE))
  t <- as.numeric(onset[ok] - win[1]); d <- as.numeric(report[ok] - onset[ok])
  # log-linear quasi-Poisson trend of the delay (skewed counts); change = fitted mean at the end minus the start
  f <- glm(d ~ t, family = quasipoisson); co <- summary(f)$coefficients
  span <- diff(range(t)); mu <- predict(f, data.frame(t = range(t)), type = "response"); change <- unname(mu[2] - mu[1])
  pv <- if (all(d == d[1])) 1 else co["t", 4]
  list(assessable = TRUE, n = n, span_days = span, mean_delay = mean(d), change_days = change,
       p_value = pv, threshold_days = threshold,
       drift = isTRUE(pv < 0.05 && abs(change) >= threshold))
}

# The adjusted analysis. series: data.frame(date, cases) = the analyse outcome series (known
# onsets, or report dates); cases: expand_counts() of the population; returns the per-imputation
# series, the pooled estimate and the diagnostics.
adjusted_growth <- function(series, cases, win, cutoff, set) {
  dates <- as.Date(series$date); M <- set$M; D <- as.integer(set$max_delay_days)
  known <- !is.na(cases$onset)
  donors_all <- cases[known & !is.na(cases$report) & cases$report >= cases$onset, ]
  missing <- if (set$impute) cases[!known & !is.na(cases$report), ] else cases[0, ]
  set.seed(set$seed)
  reps <- vector("list", M); fits <- vector("list", M)
  for (m in seq_len(M)) {
    donors <- if (M > 1) donors_all[sample.int(nrow(donors_all), nrow(donors_all), replace = TRUE), ] else donors_all
    imp <- integer(length(dates)); before <- 0L; tiers <- character()
    if (set$impute && nrow(missing)) {
      im <- impute_onsets(missing, donors, set$donor_window_days, set$min_donors)
      on <- im$onset; tiers <- im$tier
      before <- sum(on < dates[1])
      imp <- as.integer(table(factor(as.character(on[on >= dates[1]]), levels = as.character(dates))))
    }
    p <- if (set$nowcast) expected_fraction(dates, cutoff, delay_cdf(donors$onset, donors$report, cutoff, D)) else rep(1, length(dates))
    y <- series$cases + imp
    reps[[m]] <- data.frame(imputation = m, date = dates, cases = y, imputed = imp, expected_fraction = p)
    attr(reps[[m]], "before") <- before; attr(reps[[m]], "tiers") <- tiers
    fits[[m]] <- fit_growth_offset(dates, y, p, win)
  }
  pooled <- pool_rubin(fits)
  list(reps = reps, fits = fits, pooled = pooled, n_missing_imputed = nrow(missing),
       n_donors = nrow(donors_all), before = vapply(reps, function(x) attr(x, "before"), 0L),
       tiers = { tt <- table(unlist(lapply(reps, function(x) attr(x, "tiers")))); setNames(as.integer(tt), names(tt)) },
       F_full = if (nrow(donors_all)) delay_cdf(donors_all$onset, donors_all$report, cutoff, D) else rep(1, D + 1),
       share_delay_above_D = if (nrow(donors_all)) mean(as.integer(donors_all$report - donors_all$onset) > D) else 0)
}
