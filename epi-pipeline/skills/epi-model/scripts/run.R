#!/usr/bin/env Rscript
# epi-model: daily incidence -> 03_model/{estimates.csv, model_fit.csv, model_report.json}
# Method v0: log-linear quasi-Poisson regression of daily counts on time
# (growth rate r), R via the Wallinga-Lipsitch relation for a gamma generation interval.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "03_model"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
ms <- spec$model

daily <- read.csv(file.path(run_dir, "02_analyse", "incidence_daily.csv"))
daily$date <- as.Date(daily$date)
cutoff <- as.Date(spec$data$cutoff_date)

if (identical(ms$fit_window, "auto")) {
  win <- c(min(daily$date), cutoff - ms$right_truncation_days)
} else {
  win <- as.Date(unlist(ms$fit_window))
}
in_win <- daily$date >= win[1] & daily$date <= win[2]
fit_df <- daily[in_win, ]
fit_df$t <- as.numeric(fit_df$date - win[1])

warnings <- character()
if (nrow(fit_df) < 14) warnings <- c(warnings, sprintf("short fit window (%d days)", nrow(fit_df)))
if (sum(fit_df$cases) < 30) warnings <- c(warnings, sprintf("few cases in window (%d)", sum(fit_df$cases)))

fit <- glm(cases ~ t, family = quasipoisson(link = "log"), data = fit_df)
co <- summary(fit)$coefficients
r <- co["t", "Estimate"]; se <- co["t", "Std. Error"]
r_ci <- r + c(-1, 1) * qnorm(0.975) * se
dispersion <- summary(fit)$dispersion
if (dispersion > 3) warnings <- c(warnings, sprintf("strong overdispersion (%.1f)", dispersion))

# residual check: is a straight line on the log scale adequate? (half-window comparison)
half <- fit_df$t >= median(fit_df$t)
r_halves <- sapply(split(fit_df, half), function(d)
  tryCatch(coef(glm(cases ~ t, family = quasipoisson, data = d))["t"], error = function(e) NA))
if (all(!is.na(r_halves)) && abs(diff(r_halves)) > 2 * max(abs(r), 0.02))
  warnings <- c(warnings, "growth rate differs strongly between first and second half of window")

gi <- ms$generation_interval
k <- gi$mean^2 / gi$sd^2; theta <- gi$sd^2 / gi$mean
R_of <- function(rr) ifelse(1 + rr * theta > 0, (1 + rr * theta)^k, NA)

if (r >= 0) {
  dt <- c(log(2) / r, rev(log(2) / r_ci)); dt_name <- "doubling_time"
  if (r_ci[1] <= 0) dt[3] <- Inf
} else {
  dt <- c(log(2) / -r, rev(log(2) / -r_ci)); dt_name <- "halving_time"
  if (r_ci[2] >= 0) dt[3] <- Inf
}
dt <- c(dt[1], sort(dt[2:3]))
est <- data.frame(
  parameter = c("growth_rate", dt_name, "R"),
  estimate  = c(r, dt[1], R_of(r)),
  lower     = c(r_ci[1], dt[2], R_of(r_ci[1])),
  upper     = c(r_ci[2], dt[3], R_of(r_ci[2])),
  unit      = c("per day", "days", "dimensionless"),
  method    = c("log-linear quasi-Poisson", "log(2) / abs(r)",
                sprintf("Wallinga-Lipsitch, gamma GI mean %.1f sd %.1f", gi$mean, gi$sd)))
write.csv(est, file.path(out, "estimates.csv"), row.names = FALSE)

# fitted curve over the whole series (extrapolated outside the window)
nd <- data.frame(t = as.numeric(daily$date - win[1]))
pr <- predict(fit, newdata = nd, type = "link", se.fit = TRUE)
z <- qnorm(0.975)
mf <- data.frame(date = format(daily$date), observed = daily$cases,
                 fitted = exp(pr$fit), lower = exp(pr$fit - z * pr$se.fit),
                 upper = exp(pr$fit + z * pr$se.fit), in_window = in_win)
write.csv(mf, file.path(out, "model_fit.csv"), row.names = FALSE)

write_json(list(method = ms$method, fit_window = format(win), n_days = nrow(fit_df),
                n_cases_in_window = sum(fit_df$cases),
                right_truncation_days = ms$right_truncation_days,
                dispersion = dispersion, r_first_half = unname(r_halves[1]),
                r_second_half = unname(r_halves[2]), warnings = warnings),
           file.path(out, "model_report.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(sprintf("model: r = %.3f/day (%.3f to %.3f), R = %.2f, %d warnings\n",
            r, r_ci[1], r_ci[2], R_of(r), length(warnings)))
