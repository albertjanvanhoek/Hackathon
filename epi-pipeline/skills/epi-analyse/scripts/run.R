#!/usr/bin/env Rscript
# epi-analyse: clean linelist -> 02_analyse/{incidence_daily.csv, incidence_weekly.csv, summary.json}
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "02_analyse"); dir.create(out, recursive = TRUE, showWarnings = FALSE)

clean <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character",
                  na.strings = character(0))
onset <- as.Date(clean$date_onset[clean$date_onset != ""])
cutoff <- as.Date(spec$data$cutoff_date)

# daily incidence by onset, zeros filled up to the cutoff
days  <- seq(min(onset), cutoff, by = "day")
daily <- data.frame(date = days, cases = as.integer(table(factor(onset, levels = as.character(days)))))
write.csv(transform(daily, date = format(date)), file.path(out, "incidence_daily.csv"), row.names = FALSE)

# ISO weeks (Monday start)
week_start <- daily$date - (as.integer(format(daily$date, "%u")) - 1L)
weekly <- aggregate(cases ~ week_start, data = data.frame(week_start, cases = daily$cases), FUN = sum)
weekly$iso_week <- format(weekly$week_start, "%G-W%V")
weekly <- weekly[, c("week_start", "iso_week", "cases")]
write.csv(transform(weekly, week_start = format(week_start)), file.path(out, "incidence_weekly.csv"),
          row.names = FALSE)

# descriptive summary
bands <- unlist(spec$reference$age_bands)
age <- suppressWarnings(as.numeric(clean$age_years))
age_band <- cut(age, breaks = bands, right = FALSE, include.lowest = TRUE)
tab <- function(x) as.list(table(x, useNA = "no"))
summary_json <- list(
  n_cases = nrow(clean), n_with_onset = length(onset),
  n_missing_onset = nrow(clean) - length(onset),
  first_onset = format(min(onset)), last_onset = format(max(onset)),
  cutoff_date = format(cutoff),
  median_age = median(age, na.rm = TRUE), n_missing_age = sum(is.na(age)),
  by_sex = tab(clean$sex), by_district = tab(clean$district),
  by_age_band = c(tab(age_band), list(missing = sum(is.na(age)))))
write_json(summary_json, file.path(out, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(sprintf("analyse: %d cases with onset, %d weeks\n", length(onset), nrow(weekly)))
