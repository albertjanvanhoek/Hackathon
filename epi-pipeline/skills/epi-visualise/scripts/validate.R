#!/usr/bin/env Rscript
# Validator for epi-visualise: figures exist and show the same numbers as the data.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]; dir <- file.path(run_dir, "04_visualise")
checks <- list()
check <- function(name, ok, detail = "") {
  checks[[length(checks) + 1]] <<- list(name = name, passed = isTRUE(ok), detail = detail)
}
done <- function() {
  passed <- all(vapply(checks, `[[`, TRUE, "passed"))
  write_json(list(stage = "visualise", passed = passed, checks = checks),
             file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE)
  quit(save = "no", status = if (passed) 0 else 1)
}
check("figures.json present", file.exists(file.path(dir, "figures.json")))
if (!file.exists(file.path(dir, "figures.json"))) done()
figs <- fromJSON(file.path(dir, "figures.json"))
for (f in figs$file) {
  p <- file.path(dir, f)
  check(paste("figure exists and is non-trivial:", f), file.exists(p) && file.size(p) > 5000)
}
n_onset <- sum(read.csv(file.path(run_dir, "02_analyse", "incidence_daily.csv"))$cases)
check("every figure plots all cases with onset", all(figs$total_plotted == n_onset),
      paste(figs$total_plotted, collapse = ", "))
done()
