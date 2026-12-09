#!/usr/bin/env Rscript
# Validator for epi-analyse: recomputes every count from 01_clean/clean.csv, restricted to the
# population as defined in the SPEC (not in question.json, so a protocol error is not reproduced).
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("analyse")
all_rec <- read.csv(V$path("01_clean", "clean.csv"), colClasses = "character", na.strings = character(0))
P <- V$spec$question$population
everyone <- function(x) identical(unlist(x), "all")
a <- suppressWarnings(as.numeric(all_rec$age_years))
keep <- rep(TRUE, nrow(all_rec))
if (!everyone(P$districts)) keep <- keep & all_rec$district %in% unlist(P$districts)
if (!everyone(P$sex)) keep <- keep & all_rec$sex %in% unlist(P$sex)
if (!everyone(P$age_years)) { r <- as.numeric(unlist(P$age_years)); keep <- keep & !is.na(a) & a >= r[1] & a <= r[2] }
clean  <- all_rec[keep, ]
daily  <- V$read("02_analyse/incidence_daily.csv", colClasses = c("character", "numeric"))
weekly <- V$read("02_analyse/incidence_weekly.csv", colClasses = c("character", "character", "numeric"))
comp   <- V$read("02_analyse/completeness_weekly.csv", colClasses = c("character", "character", "numeric", "numeric", "numeric"))
smry   <- jsonlite::fromJSON(V$path("02_analyse", "summary.json"))
cutoff <- as.Date(V$spec$data$cutoff_date)
mon <- function(d) d - (as.integer(format(d, "%u")) - 1L)
is_count <- function(x) all(is.finite(x)) && all(x >= 0) && all(x == round(x))

on <- as.Date(clean$date_onset[clean$date_onset != ""])
# the outcome date as the SPEC defines it (v0.9: onset by default, report date when the question says so)
by_report <- identical(V$spec$question$outcome$date_basis, "report")
od <- if (by_report) as.Date(clean$date_report[clean$date_report != ""]) else on
exp_days <- seq(min(od), cutoff, by = "day")
exp_daily <- as.integer(table(factor(as.character(od), levels = as.character(exp_days))))
V$safe("daily_recomputed", is_count(daily$cases) && identical(daily$date, format(exp_days)) &&
         identical(as.integer(daily$cases), exp_daily), "per-date comparison with clean.csv")
V$check("ends_at_cutoff", tail(daily$date, 1) == format(cutoff))

V$safe("weekly_recomputed", {
  w <- tapply(exp_daily, format(mon(exp_days)), sum)
  is_count(weekly$cases) && identical(weekly$week_start, names(w)) &&
    identical(as.integer(weekly$cases), as.integer(w)) &&
    identical(weekly$iso_week, format(as.Date(names(w)), "%G-W%V"))
}, "per-week comparison with clean.csv")

V$safe("population_recomputed", smry$n_records_clean == nrow(all_rec) && smry$n_outside_population == sum(!keep) &&
         smry$n_cases == sum(keep), sprintf("%d of %d cleaned records in the population", sum(keep), nrow(all_rec)))

V$safe("strata_recomputed", {
  same <- function(a, b) identical(sort(unlist(a)), sort(unlist(as.list(table(b)))))
  smry$n_cases == nrow(clean) && smry$n_with_onset == length(on) &&
    smry$n_missing_onset == nrow(clean) - length(on) &&
    same(smry$by_sex, clean$sex) && same(smry$by_district, clean$district)
})

V$safe("completeness_recomputed", {
  r <- clean$date_report != ""
  wk <- format(mon(as.Date(clean$date_report[r])))
  n  <- tapply(rep(1L, sum(r)), wk, sum); k <- tapply(as.integer(clean$date_onset[r] != ""), wk, sum)
  identical(comp$report_week_start, names(n)) && identical(as.integer(comp$n_cases), as.integer(n)) &&
    identical(as.integer(comp$n_with_onset), as.integer(k)) &&
    all(abs(comp$prop_with_onset - k / n) < 1e-3)
})
# v0.9: the aggregated report x onset x district table and the missingness table
V$safe("report_onset_recomputed", {
  roc <- V$read("02_analyse/report_onset_counts.csv", colClasses = c("character", "character", "character", "numeric"))
  key <- function(r, o, d) paste(r, o, d, sep = "|")
  exp <- table(key(clean$date_report, clean$date_onset, clean$district))
  got <- setNames(roc$cases, key(roc$date_report, roc$date_onset, roc$district))
  !anyDuplicated(names(got)) && setequal(names(got), names(exp)) && all(got[names(exp)] == as.integer(exp)) &&
    sum(roc$cases) == nrow(clean)
}, "per (report date, onset date, district) comparison with clean.csv")

V$safe("missingness_recomputed", {
  ms <- V$read("02_analyse/missingness.csv", colClasses = c("character", "character", "numeric", "numeric", "numeric", "character"))
  bands <- unlist(V$spec$reference$age_bands)
  ab <- cut(a[keep], breaks = bands, right = FALSE, include.lowest = TRUE)
  y <- as.integer(clean$date_onset != "")
  g <- list(district = clean$district, sex = clean$sex, age_band = ifelse(is.na(ab), "unknown", as.character(ab)),
            report_week = ifelse(clean$date_report == "", "unknown", format(mon(as.Date(ifelse(clean$date_report == "", "1970-01-01", clean$date_report))))))
  all(vapply(names(g), function(v) {
    m <- ms[ms$variable == v, ]; lv <- sort(unique(g[[v]]))
    n <- as.integer(table(factor(g[[v]], levels = lv))); k <- as.integer(tapply(y, factor(g[[v]], levels = lv), sum))
    # likelihood-ratio statistic from the binomial log-likelihoods of the level shares (no glm)
    ll <- function(k, n) sum(ifelse(k > 0, k * log(k / n), 0) + ifelse(n - k > 0, (n - k) * log((n - k) / n), 0))
    testable <- length(lv) > 1 && sum(k) > 0 && sum(k) < sum(n)
    p <- if (testable) pchisq(2 * (ll(k, n) - ll(sum(k), sum(n))), length(lv) - 1, lower.tail = FALSE) else NA
    pv <- suppressWarnings(as.numeric(m$p_value))
    identical(m$level, lv) && all(m$n_cases == n) && all(m$n_with_onset == k) && all(abs(m$prop_with_onset - k / n) < 1e-3) &&
      (if (is.na(p)) all(m$p_value == "") else all(abs(pv - p) <= 1e-4 + 1e-3 * p))
  }, TRUE)) && setequal(unique(ms$variable), names(g))
}, "counts per level and the likelihood-ratio p-value per variable, recomputed without glm")
V$finish()
