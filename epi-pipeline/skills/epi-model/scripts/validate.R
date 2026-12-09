#!/usr/bin/env Rscript
# Validator for epi-model: refits from the series and re-derives every reported quantity.
# Deliberately does not source model_core.R or adjust_core.R, so a bug there is not reproduced here.
# v0.9: the growth rate is refitted on every series in imputations.csv and pooled with Rubin's rules
# implemented here; the series are checked against 02_analyse; the delay distribution and the
# observation diagnostics are recomputed from 02_analyse with independent code.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("model")
spec <- V$spec; gi <- spec$model$generation_interval
est   <- V$read("03_model/estimates.csv")
mf    <- V$read("03_model/model_fit.csv")
imp   <- V$read("03_model/imputations.csv")
dd    <- V$read("03_model/delay_distribution.csv")
rep   <- jsonlite::fromJSON(V$path("03_model", "model_report.json"))
daily <- V$read("02_analyse/incidence_daily.csv")
comp  <- V$read("02_analyse/completeness_weekly.csv")
roc   <- V$read("02_analyse/report_onset_counts.csv", colClasses = c("character", "character", "character", "numeric"))
Q     <- jsonlite::fromJSON(V$path("00_protocol", "question.json"), simplifyVector = FALSE)
tol <- function(a, b, rel = 1e-6) isTRUE(all(abs(a - b) <= rel * pmax(1, abs(b))) || all(is.infinite(a) & is.infinite(b) & sign(a) == sign(b)))
row <- function(p) est[est$parameter == p, ]
cutoff <- as.Date(spec$data$cutoff_date)

# the outcome handling as the SPEC defines it (defaults = v0.8 behaviour)
o <- spec$question$outcome
impute <- identical(o$missing_onset, "impute"); nowcast <- identical(o$recent_days, "nowcast")
by_report <- identical(o$date_basis, "report")
adj <- spec$model$adjustment
M <- if (impute || nowcast) as.integer(adj$imputations %||% 20L) else 1L
Dmax <- as.integer(adj$max_delay_days %||% 28L)

V$check("parameters_unique", !anyDuplicated(est$parameter) && nrow(est) == 3 &&
          all(c("growth_rate", "R") %in% est$parameter) &&
          sum(est$parameter %in% c("doubling_time", "halving_time")) == 1,
        paste(est$parameter, collapse = ","))

win <- as.Date(rep$fit_window)
V$check("window_excludes_truncation",
        win[2] <= cutoff - spec$model$right_truncation_days && win[1] < win[2])

V$safe("growth_rate_refit", {
  ids <- sort(unique(imp$imputation))
  fits <- lapply(ids, function(m) {
    d <- imp[imp$imputation == m & as.Date(imp$date) >= win[1] & as.Date(imp$date) <= win[2], ]
    d$t <- as.numeric(as.Date(d$date) - win[1]); d$lp <- log(d$expected_fraction)
    f <- glm(cases ~ t, offset = lp, family = quasipoisson, data = d)
    list(b = coef(f), V = vcov(f), n = nrow(d))
  })
  B <- do.call(rbind, lapply(fits, `[[`, "b")); qbar <- colMeans(B)
  W <- Reduce(`+`, lapply(fits, `[[`, "V")) / length(fits)
  k <- length(fits)
  if (k == 1) { se <- sqrt(W[2, 2]); q <- qnorm(.975) } else {
    b <- var(B[, 2]); Tt <- W[2, 2] + (1 + 1 / k) * b; se <- sqrt(Tt)
    lam <- min(1, (1 + 1 / k) * b / Tt); dfc <- fits[[1]]$n - 2
    v1 <- if (lam > 0) (k - 1) / lam^2 else Inf; v2 <- (dfc + 1) / (dfc + 3) * dfc * (1 - lam)
    q <- qt(.975, 1 / (1 / v1 + 1 / v2))
  }
  r <- row("growth_rate")
  identical(ids, seq_len(M)) && identical(as.integer(Q$outcome$operational$n_series %||% 1L), M) &&
    tol(r$estimate, qbar[2]) && tol(r$lower, qbar[2] - q * se) && tol(r$upper, qbar[2] + q * se) &&
    r$lower <= r$estimate && r$estimate <= r$upper
}, sprintf("independent refit of %d series in the reported window, pooled with Rubin's rules", M))

V$safe("R_recomputed", {
  r <- row("growth_rate"); R <- row("R")
  k <- gi$mean^2 / gi$sd^2; th <- gi$sd^2 / gi$mean
  Rf <- function(x) (1 + x * th)^k
  gi$sd > 0 && tol(R$estimate, Rf(r$estimate)) && tol(R$lower, Rf(r$lower)) && tol(R$upper, Rf(r$upper)) &&
    ((r$estimate > 0) == (R$estimate > 1))
})

V$safe("duration_recomputed", {
  r <- row("growth_rate"); du <- est[est$parameter %in% c("doubling_time", "halving_time"), ]
  vals <- c(du$lower, du$estimate, du$upper)
  inv <- function(x) if (x == 0) Inf else log(2) / abs(x)
  ok_shape <- all(vals > 0) && du$lower <= du$estimate && du$estimate <= du$upper
  if (r$estimate > 0) {
    du$parameter == "doubling_time" && tol(du$estimate, inv(r$estimate)) &&
      tol(du$lower, if (r$upper > 0) inv(r$upper) else Inf) && tol(du$upper, if (r$lower > 0) inv(r$lower) else Inf) && ok_shape
  } else {
    du$parameter == "halving_time" && tol(du$estimate, inv(r$estimate)) &&
      tol(du$lower, if (r$lower < 0) inv(r$lower) else Inf) && tol(du$upper, if (r$upper < 0) inv(r$upper) else Inf) && ok_shape
  }
}, "durations must be positive, ordered and equal log(2)/|r| at the matching bounds")

V$safe("fit_matches_incidence", {
  adj_exp <- as.numeric(tapply(imp$cases / imp$expected_fraction, imp$date, sum)[daily$date]) / M
  identical(mf$date, daily$date) && identical(as.numeric(mf$observed), as.numeric(daily$cases)) &&
    all(is.finite(mf$fitted)) && all(mf$fitted > 0) && tol(mf$adjusted, adj_exp) &&
    (impute || nowcast || identical(as.numeric(mf$adjusted), as.numeric(mf$observed))) &&
    sum(mf$in_window) == rep$n_days && sum(mf$observed[mf$in_window]) == rep$n_cases_in_window
})

# ---- v0.9 ------------------------------------------------------------------------------------
# cases with a report date but no onset date, from 02_analyse (not from the model's own account)
miss_rep <- as.Date(roc$date_report[roc$date_onset == "" & roc$date_report != ""])
miss_n <- roc$cases[roc$date_onset == "" & roc$date_report != ""]
V$safe("imputation_consistent", {
  before <- unlist(rep$adjustment$imputed_before_series)
  per_m <- lapply(seq_len(M), function(m) {
    x <- imp[imp$imputation == m, ]; x <- x[order(x$date), ]
    known_ok <- identical(x$date, daily$date) && all(x$cases - x$imputed == daily$cases) && all(x$imputed >= 0)
    if (!impute) return(known_ok && all(x$imputed == 0) && isTRUE(before[m] == 0))
    # every imputed onset lies on or before its report date: by any day, at least as many onsets
    # have been imputed as cases without onset have been reported
    reported_by <- vapply(as.Date(x$date), function(d) sum(miss_n[miss_rep <= d]), 0)
    known_ok && sum(x$imputed) + before[m] == sum(miss_n) && all(cumsum(x$imputed) + before[m] >= reported_by)
  })
  length(before) == M && all(unlist(per_m))
}, sprintf("%d series: known cases equal incidence_daily.csv; imputed cases conserved (%d without onset) and never after their report date",
           M, sum(miss_n)))

# reverse-time estimator of F(0..D), written as products of conditional shares over the triangle
rev_cdf <- function(on, rp, C, D) {
  ok <- !is.na(on) & !is.na(rp) & rp >= on
  dl <- pmin(as.integer(rp[ok] - on[ok]), D); on <- as.integer(on[ok]); C <- as.integer(C)
  ratio <- vapply(0:(D - 1), function(k) { s <- on <= C - k - 1; n1 <- sum(s & dl <= k + 1); if (n1) sum(s & dl <= k) / n1 else 1 }, 0)
  pmax(c(rev(cumprod(rev(ratio))), 1), 0.01)
}
cases_on <- as.Date(ifelse(roc$date_onset == "", NA, roc$date_onset))[rep(seq_len(nrow(roc)), roc$cases)]
cases_rp <- as.Date(ifelse(roc$date_report == "", NA, roc$date_report))[rep(seq_len(nrow(roc)), roc$cases)]
V$safe("nowcast_fraction_recomputed", {
  F <- rev_cdf(cases_on, cases_rp, cutoff, Dmax)
  shape_ok <- all(vapply(seq_len(M), function(m) {
    x <- imp[imp$imputation == m, ]; x <- x[order(x$date), ]; p <- x$expected_fraction; d <- as.Date(x$date)
    all(p > 0 & p <= 1) && all(p[d <= cutoff - Dmax] == 1) && all(diff(p) <= 1e-12)
  }, TRUE))
  pbar <- tapply(imp$expected_fraction, imp$date, mean)
  dwin <- names(pbar)[as.Date(names(pbar)) >= win[1] & as.Date(names(pbar)) <= win[2]]
  p_full <- F[pmin(as.integer(cutoff - as.Date(dwin)), Dmax) + 1]
  shape_ok && identical(dd$delay, 0:Dmax) && tol(dd$cdf, F) &&
    (if (nowcast) all(abs(pbar[dwin] - p_full) <= 0.15) else all(imp$expected_fraction == 1))
}, "delay distribution recomputed (reverse-time estimator); every series' expected fractions in (0, 1], 1 beyond the maximum delay, non-increasing towards the cutoff, and on average within 0.15 of the full-data estimate")

V$safe("observation_drift_recomputed", {
  # onset-date completeness by report week within the window (binomial trend), as defined in SKILL.md
  w <- comp[as.Date(comp$report_week_start) + 6 >= win[1] & as.Date(comp$report_week_start) <= win[2] & comp$n_cases >= 5, ]
  thr <- spec$model$completeness_drift_threshold
  cd <- if (nrow(w) < 3) FALSE else {
    i <- seq_len(nrow(w)) - 1
    f <- glm(cbind(n_with_onset, n_cases - n_with_onset) ~ i, family = binomial, data = cbind(w, i = i))
    pr <- predict(f, data.frame(i = c(0, max(i))), type = "response")
    pv <- if (all(w$n_with_onset == w$n_cases)) 1 else summary(f)$coefficients[2, 4]
    pv < 0.05 && abs(pr[2] - pr[1]) >= thr
  }
  # delay trend: cases with both dates, onset in [window start, min(window end, cutoff - D)]
  ok <- !is.na(cases_on) & !is.na(cases_rp) & cases_rp >= cases_on & cases_on >= win[1] & cases_on <= min(win[2], cutoff - Dmax)
  ddrift <- if (sum(ok) < 20 || length(unique(cases_on[ok])) < 7) FALSE else {
    t <- as.numeric(cases_on[ok] - win[1]); y <- as.numeric(cases_rp[ok] - cases_on[ok])
    if (all(y == y[1])) FALSE else {
      f <- glm(y ~ t, family = quasipoisson); b <- coef(f)
      ch <- exp(b[1] + b[2] * max(t)) - exp(b[1] + b[2] * min(t))
      summary(f)$coefficients[2, 4] < 0.05 && abs(ch) >= as.numeric(adj$delay_drift_days %||% 2)
    }
  }
  uses_completeness <- !by_report && !impute; uses_delay <- by_report || impute || nowcast
  expect <- (uses_completeness && cd) || (uses_delay && ddrift)
  identical(isTRUE(rep$completeness_trend$drift), isTRUE(cd)) && identical(isTRUE(rep$delay_trend$drift), isTRUE(ddrift)) &&
    identical(isTRUE(rep$observation_drift), expect)
}, "completeness and delay trends recomputed; the drift flag follows the protocol's rule for this outcome handling")
V$finish()
