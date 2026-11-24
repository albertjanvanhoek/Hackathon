#!/usr/bin/env Rscript
# Validator for epi-model.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]; dir <- file.path(run_dir, "03_model")
checks <- list()
check <- function(name, ok, detail = "") {
  checks[[length(checks) + 1]] <<- list(name = name, passed = isTRUE(ok), detail = detail)
}
done <- function() {
  passed <- all(vapply(checks, `[[`, TRUE, "passed"))
  write_json(list(stage = "model", passed = passed, checks = checks),
             file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE)
  quit(save = "no", status = if (passed) 0 else 1)
}
files_ok <- all(file.exists(file.path(dir, c("estimates.csv", "model_fit.csv", "model_report.json"))))
check("output files present", files_ok); if (!files_ok) done()

est <- read.csv(file.path(dir, "estimates.csv"))
mf  <- read.csv(file.path(dir, "model_fit.csv"))
rep <- fromJSON(file.path(dir, "model_report.json"))

check("estimates columns match contract",
      identical(names(est), c("parameter", "estimate", "lower", "upper", "unit", "method")))
check("required parameters present",
      all(c("growth_rate", "R") %in% est$parameter) &&
        any(c("doubling_time", "halving_time") %in% est$parameter))
r <- est[est$parameter == "growth_rate", ]
check("growth rate finite with ordered interval",
      is.finite(r$estimate) && r$lower <= r$estimate && r$estimate <= r$upper)
check("growth rate plausible (|r| < 1 per day)", abs(r$estimate) < 1, sprintf("r = %.3f", r$estimate))
R <- est[est$parameter == "R", ]
check("R positive with ordered interval", R$estimate > 0 && R$lower <= R$estimate && R$estimate <= R$upper)
check("sign of r and R consistent", (r$estimate > 0) == (R$estimate > 1))
check("fit window excludes truncated days",
      as.Date(rep$fit_window[2]) <= as.Date(spec$data$cutoff_date) - spec$model$right_truncation_days)
check("fitted values finite and positive", all(is.finite(mf$fitted)) && all(mf$fitted > 0))
check("fit window has at least 7 days", rep$n_days >= 7, sprintf("%d days", rep$n_days))
done()
