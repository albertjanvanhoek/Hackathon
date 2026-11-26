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
exp_days <- seq(min(on), cutoff, by = "day")
exp_daily <- as.integer(table(factor(as.character(on), levels = as.character(exp_days))))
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
V$finish()
