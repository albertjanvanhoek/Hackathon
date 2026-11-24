#!/usr/bin/env Rscript
# Validator for epi-analyse.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]; dir <- file.path(run_dir, "02_analyse")
checks <- list()
check <- function(name, ok, detail = "") {
  checks[[length(checks) + 1]] <<- list(name = name, passed = isTRUE(ok), detail = detail)
}
done <- function() {
  passed <- all(vapply(checks, `[[`, TRUE, "passed"))
  write_json(list(stage = "analyse", passed = passed, checks = checks),
             file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE)
  quit(save = "no", status = if (passed) 0 else 1)
}
files_ok <- all(file.exists(file.path(dir, c("incidence_daily.csv", "incidence_weekly.csv", "summary.json"))))
check("output files present", files_ok); if (!files_ok) done()

daily  <- read.csv(file.path(dir, "incidence_daily.csv"))
weekly <- read.csv(file.path(dir, "incidence_weekly.csv"))
smry   <- fromJSON(file.path(dir, "summary.json"))
clean  <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character",
                   na.strings = character(0))

d <- as.Date(daily$date)
check("daily columns match contract", identical(names(daily), c("date", "cases")))
check("weekly columns match contract", identical(names(weekly), c("week_start", "iso_week", "cases")))
check("daily dates contiguous", all(diff(d) == 1))
check("daily series ends at cutoff", max(d) == as.Date(spec$data$cutoff_date))
check("no negative counts", all(daily$cases >= 0) && all(weekly$cases >= 0))
n_onset <- sum(clean$date_onset != "")
check("daily total equals cases with onset", sum(daily$cases) == n_onset,
      sprintf("%d vs %d", sum(daily$cases), n_onset))
check("weekly total equals daily total", sum(weekly$cases) == sum(daily$cases))
check("summary counts consistent", smry$n_cases == nrow(clean) &&
        smry$n_with_onset + smry$n_missing_onset == smry$n_cases)
check("weeks start on Monday", all(format(as.Date(weekly$week_start), "%u") == "1"))
done()
