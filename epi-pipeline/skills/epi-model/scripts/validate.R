#!/usr/bin/env Rscript
# Validator for epi-model: refits from incidence and re-derives every reported quantity.
# Deliberately does not source model_core.R, so a bug there is not reproduced here.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("model")
spec <- V$spec; gi <- spec$model$generation_interval
est   <- V$read("03_model/estimates.csv")
mf    <- V$read("03_model/model_fit.csv")
rep   <- jsonlite::fromJSON(V$path("03_model", "model_report.json"))
daily <- V$read("02_analyse/incidence_daily.csv")
tol <- function(a, b, rel = 1e-6) isTRUE(all(abs(a - b) <= rel * pmax(1, abs(b))) || all(is.infinite(a) & is.infinite(b) & sign(a) == sign(b)))
row <- function(p) est[est$parameter == p, ]

V$check("parameters_unique", !anyDuplicated(est$parameter) && nrow(est) == 3 &&
          all(c("growth_rate", "R") %in% est$parameter) &&
          sum(est$parameter %in% c("doubling_time", "halving_time")) == 1,
        paste(est$parameter, collapse = ","))

win <- as.Date(rep$fit_window)
V$check("window_excludes_truncation",
        win[2] <= as.Date(spec$data$cutoff_date) - spec$model$right_truncation_days && win[1] < win[2])

V$safe("growth_rate_refit", {
  d <- daily[as.Date(daily$date) >= win[1] & as.Date(daily$date) <= win[2], ]
  d$t <- as.numeric(as.Date(d$date) - win[1])
  co <- summary(glm(cases ~ t, family = quasipoisson, data = d))$coefficients
  r <- row("growth_rate")
  tol(r$estimate, co["t", 1]) && tol(r$lower, co["t", 1] - qnorm(.975) * co["t", 2]) &&
    tol(r$upper, co["t", 1] + qnorm(.975) * co["t", 2]) && r$lower <= r$estimate && r$estimate <= r$upper
}, "independent glm refit on incidence_daily.csv within the reported window")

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

V$safe("fit_matches_incidence", identical(mf$date, daily$date) && identical(as.numeric(mf$observed), as.numeric(daily$cases)) &&
         all(is.finite(mf$fitted)) && all(mf$fitted > 0) &&
         sum(mf$in_window) == rep$n_days && sum(mf$observed[mf$in_window]) == rep$n_cases_in_window)
V$finish()
