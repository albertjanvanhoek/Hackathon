#!/usr/bin/env Rscript
# Validator for epi-report: numbers match the model, figures resolve, no row-level data leaks.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]; dir <- file.path(run_dir, "05_report")
checks <- list()
check <- function(name, ok, detail = "") {
  checks[[length(checks) + 1]] <<- list(name = name, passed = isTRUE(ok), detail = detail)
}
done <- function() {
  passed <- all(vapply(checks, `[[`, TRUE, "passed"))
  write_json(list(stage = "report", passed = passed, checks = checks),
             file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE)
  quit(save = "no", status = if (passed) 0 else 1)
}
p <- file.path(dir, "report.md")
check("report.md present", file.exists(p)); if (!file.exists(p)) done()
txt <- paste(readLines(p), collapse = "\n")

est <- read.csv(file.path(run_dir, "03_model", "estimates.csv"))
vals <- formatC(c(est$estimate, est$lower, est$upper)[is.finite(c(est$estimate, est$lower, est$upper))],
                format = "f", digits = 3)
missing <- vals[!vapply(vals, function(v) grepl(v, txt, fixed = TRUE), TRUE)]
check("all model estimates appear in the report", !length(missing), paste(missing, collapse = ", "))

imgs <- regmatches(txt, gregexpr("\\]\\(([^)]+\\.png)\\)", txt))[[1]]
imgs <- sub("^\\]\\(", "", sub("\\)$", "", imgs))
check("report embeds figures", length(imgs) >= 2)
check("figure links resolve", all(file.exists(file.path(dir, imgs))), paste(imgs, collapse = ", "))

ids <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character")$case_id
leaked <- ids[vapply(ids, function(i) grepl(paste0("\\b", i, "\\b"), txt), TRUE)]
check("no case ids in report (aggregates only)", !length(leaked), paste(head(leaked, 5), collapse = ", "))
check("report states the question", grepl(spec$analysis$question, txt, fixed = TRUE))
done()
