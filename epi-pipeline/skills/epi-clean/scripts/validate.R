#!/usr/bin/env Rscript
# Validator for epi-clean. Checks the contract, not the method.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); dir <- file.path(args[2], "01_clean")
checks <- list()
check <- function(name, ok, detail = "") {
  ok <- isTRUE(ok)
  checks[[length(checks) + 1]] <<- list(name = name, passed = ok, detail = detail)
}
done <- function() {
  passed <- all(vapply(checks, `[[`, TRUE, "passed"))
  write_json(list(stage = "clean", passed = passed, checks = checks),
             file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE)
  quit(save = "no", status = if (passed) 0 else 1)
}

files_ok <- all(file.exists(file.path(dir, c("clean.csv", "flags.csv", "cleaning_report.json"))))
check("output files present", files_ok)
if (!files_ok) done()

clean <- read.csv(file.path(dir, "clean.csv"), colClasses = "character", na.strings = character(0))
rep   <- fromJSON(file.path(dir, "cleaning_report.json"))
ref   <- spec$reference

check("columns match contract",
      identical(names(clean), c("case_id", "date_onset", "date_report", "sex", "age_years", "district")),
      paste(names(clean), collapse = ","))
check("case ids unique and non-empty", !anyDuplicated(clean$case_id) && all(clean$case_id != ""))
check("row conservation: clean + duplicates + excluded = raw",
      rep$n_clean + rep$n_duplicates_removed + rep$n_excluded == rep$n_raw,
      sprintf("%d + %d + %d vs %d", rep$n_clean, rep$n_duplicates_removed, rep$n_excluded, rep$n_raw))
check("n_clean matches clean.csv", rep$n_clean == nrow(clean))

lo <- as.Date(ref$plausible_onset_min); hi <- as.Date(spec$data$cutoff_date)
on <- as.Date(clean$date_onset[clean$date_onset != ""], format = "%Y-%m-%d")
check("onset dates ISO and within plausible range", !anyNA(on) && all(on >= lo & on <= hi))
rp <- as.Date(clean$date_report[clean$date_report != ""], format = "%Y-%m-%d")
check("report dates ISO", !anyNA(rp))
check("sex codes standard", all(clean$sex %in% c(names(ref$sex_codes))))
check("districts from reference list", all(clean$district %in% c(unlist(ref$districts), "unknown")))
age <- suppressWarnings(as.numeric(clean$age_years[clean$age_years != ""]))
check("ages numeric and in range", !anyNA(age) && all(age >= 0 & age <= ref$age_max))
check("at least one case with onset date", length(on) > 0)
done()
