# Core model functions for epi-model. Sourced by run.R and by evals/calibration.R,
# so the calibration experiment tests exactly the code the pipeline runs.

IMPLEMENTED_METHODS <- c("loglinear_quasipoisson")

fit_growth <- function(daily, win) {
  in_win <- daily$date >= win[1] & daily$date <= win[2]
  d <- daily[in_win, ]
  d$t <- as.numeric(d$date - win[1])
  fit <- glm(cases ~ t, family = quasipoisson(link = "log"), data = d)
  co <- summary(fit)$coefficients
  r <- co["t", "Estimate"]; se <- co["t", "Std. Error"]
  list(fit = fit, data = d, in_window = in_win, r = r, se = se,
       lower = r - qnorm(0.975) * se, upper = r + qnorm(0.975) * se,
       dispersion = summary(fit)$dispersion)
}

# Doubling or halving time with a correct interval for every sign pattern of (lower, upper).
# When the growth interval includes zero, the unbounded side is Inf (no change is plausible).
duration_from_r <- function(r, lower, upper) {
  stopifnot(lower <= r, r <= upper)
  if (r > 0 || (r == 0 && upper > 0)) {
    list(parameter = "doubling_time",
         estimate = if (r > 0) log(2) / r else Inf,
         lower = if (upper > 0) log(2) / upper else Inf,
         upper = if (lower > 0) log(2) / lower else Inf)
  } else {
    list(parameter = "halving_time",
         estimate = if (r < 0) log(2) / -r else Inf,
         lower = if (lower < 0) log(2) / -lower else Inf,
         upper = if (upper < 0) log(2) / -upper else Inf)
  }
}

# Wallinga-Lipsitch for a gamma generation interval
R_from_r <- function(r, gi_mean, gi_sd) {
  stopifnot(gi_mean > 0, gi_sd > 0)
  k <- gi_mean^2 / gi_sd^2; theta <- gi_sd^2 / gi_mean
  ifelse(1 + r * theta > 0, (1 + r * theta)^k, NA_real_)
}

# Does the share of cases with a known onset date change over the fit window (by report week)?
completeness_trend <- function(comp, win, threshold) {
  comp$report_week_start <- as.Date(comp$report_week_start)
  w <- comp[comp$report_week_start + 6 >= win[1] & comp$report_week_start <= win[2] & comp$n_cases >= 5, ]
  if (nrow(w) < 3) return(list(assessable = FALSE, drift = FALSE, weeks = nrow(w)))
  w$idx <- seq_len(nrow(w)) - 1
  g <- glm(cbind(n_with_onset, n_cases - n_with_onset) ~ idx, family = binomial, data = w)
  p_hat <- predict(g, newdata = data.frame(idx = c(0, max(w$idx))), type = "response")
  pv <- if (all(w$n_with_onset == w$n_cases)) 1 else summary(g)$coefficients["idx", "Pr(>|z|)"]
  change <- unname(p_hat[2] - p_hat[1])
  list(assessable = TRUE, weeks = nrow(w), first_prop = unname(p_hat[1]), last_prop = unname(p_hat[2]),
       change = change, p_value = pv, threshold = threshold,
       drift = isTRUE(pv < 0.05 && abs(change) >= threshold))
}
