#!/usr/bin/env Rscript
# epi-analyse: clean linelist -> 02_analyse/{incidence_daily.csv, incidence_weekly.csv,
#                                            completeness_weekly.csv, summary.json}
# Everything is computed over the PECO population (00_protocol/question.json).
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "02_analyse"); dir.create(out, recursive = TRUE, showWarnings = FALSE)

clean_all <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character",
                      na.strings = character(0))
# population restriction (P of the PECO question)
pop <- fromJSON(file.path(run_dir, "00_protocol", "question.json"))$population$operational
age_all_rec <- suppressWarnings(as.numeric(clean_all$age_years))
in_pop <- rep(TRUE, nrow(clean_all))
if (!isTRUE(pop$districts_all)) in_pop <- in_pop & clean_all$district %in% pop$districts
if (!isTRUE(pop$sex_all)) in_pop <- in_pop & clean_all$sex %in% pop$sex
if (!isTRUE(pop$age_all)) in_pop <- in_pop & !is.na(age_all_rec) & age_all_rec >= pop$age_range[1] & age_all_rec <= pop$age_range[2]
clean <- clean_all[in_pop, ]
onset <- as.Date(clean$date_onset[clean$date_onset != ""])
if (!length(onset)) stop("no population case has a known onset date")
cutoff <- as.Date(spec$data$cutoff_date)
iso_monday <- function(d) d - (as.integer(format(d, "%u")) - 1L)

# daily incidence by onset, zeros filled up to the cutoff
days  <- seq(min(onset), cutoff, by = "day")
daily <- data.frame(date = days, cases = as.integer(table(factor(as.character(onset), levels = as.character(days)))))
write.csv(transform(daily, date = format(date)), file.path(out, "incidence_daily.csv"), row.names = FALSE)

# ISO weeks (Monday start)
wk <- iso_monday(daily$date)
weekly <- aggregate(cases ~ week_start, data = data.frame(week_start = wk, cases = daily$cases), FUN = sum)
weekly$iso_week <- format(weekly$week_start, "%G-W%V")
weekly <- weekly[, c("week_start", "iso_week", "cases")]
write.csv(transform(weekly, week_start = format(week_start)), file.path(out, "incidence_weekly.csv"), row.names = FALSE)

# observation diagnostic: share of cases with a known onset date, by week of REPORT.
# A trend here can create an apparent epidemic trend in onset-based incidence.
has_rep <- clean$date_report != ""
rep_wk <- iso_monday(as.Date(clean$date_report[has_rep]))
with_on <- clean$date_onset[has_rep] != ""
comp <- aggregate(cbind(n_cases = 1L, n_with_onset = as.integer(with_on)) ~ report_week_start,
                  data = data.frame(report_week_start = rep_wk, with_on), FUN = sum)
comp$iso_week <- format(comp$report_week_start, "%G-W%V")
comp$prop_with_onset <- round(comp$n_with_onset / comp$n_cases, 4)
comp <- comp[order(comp$report_week_start), c("report_week_start", "iso_week", "n_cases", "n_with_onset", "prop_with_onset")]
write.csv(transform(comp, report_week_start = format(report_week_start)), file.path(out, "completeness_weekly.csv"), row.names = FALSE)

# descriptive summary
bands <- unlist(spec$reference$age_bands)
age <- suppressWarnings(as.numeric(clean$age_years))
age_band <- cut(age, breaks = bands, right = FALSE, include.lowest = TRUE)
tab <- function(x) as.list(table(x, useNA = "no"))
write_json(list(
  n_records_clean = nrow(clean_all), n_outside_population = sum(!in_pop),
  n_cases = nrow(clean), n_with_onset = length(onset), n_missing_onset = nrow(clean) - length(onset),
  n_without_report_date = sum(!has_rep),
  first_onset = format(min(onset)), last_onset = format(max(onset)), cutoff_date = format(cutoff),
  median_age = median(age, na.rm = TRUE), n_missing_age = sum(is.na(age)),
  by_sex = tab(clean$sex), by_district = tab(clean$district),
  by_age_band = c(tab(age_band), list(missing = sum(is.na(age))))),
  file.path(out, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(sprintf("analyse: %d cases with onset, %d weeks\n", length(onset), nrow(weekly)))
