#!/usr/bin/env Rscript
# epi-report: everything in the run folder -> 05_report/report.md (+ report.html via pandoc)
# Aggregates only: no row-level data may appear in the report.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "05_report"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
rd <- function(...) file.path(run_dir, ...)

log   <- lapply(readLines(rd("log.jsonl")), fromJSON)
start <- log[[1]]
crep  <- fromJSON(rd("01_clean", "cleaning_report.json"))
flags <- read.csv(rd("01_clean", "flags.csv"))
smry  <- fromJSON(rd("02_analyse", "summary.json"))
est   <- read.csv(rd("03_model", "estimates.csv"))
mrep  <- fromJSON(rd("03_model", "model_report.json"))

f3 <- function(x) formatC(x, format = "f", digits = 3)
f2 <- function(x) ifelse(is.finite(x), formatC(x, format = "f", digits = 2), "∞")
md_table <- function(df) {
  c(paste("|", paste(names(df), collapse = " | "), "|"),
    paste("|", paste(rep("---", ncol(df)), collapse = " | "), "|"),
    apply(df, 1, function(r) paste("|", paste(r, collapse = " | "), "|")))
}
r <- est[est$parameter == "growth_rate", ]; R <- est[est$parameter == "R", ]
dt <- est[est$parameter %in% c("doubling_time", "halving_time"), ]

verdict <- if (r$lower > 0) {
  sprintf("**The outbreak is growing.** Cases increase by about %s%% per day; they double every %s days (95%% CI %s to %s).",
          formatC(100 * (exp(r$estimate) - 1), format = "f", digits = 1),
          f2(dt$estimate), f2(dt$lower), f2(dt$upper))
} else if (r$upper < 0) {
  sprintf("**The outbreak is declining.** Cases decrease by about %s%% per day; they halve every %s days (95%% CI %s to %s).",
          formatC(100 * (1 - exp(r$estimate)), format = "f", digits = 1),
          f2(dt$estimate), f2(dt$lower), f2(dt$upper))
} else {
  "**The trend is uncertain.** The confidence interval of the growth rate includes zero."
}

issue_tab <- if (nrow(flags)) {
  agg <- aggregate(row ~ issue + action, data = flags, FUN = length)
  names(agg)[3] <- "n"; agg[order(-agg$n), ]
} else data.frame(issue = "none", action = "", n = 0)

val <- do.call(rbind, lapply(c("01_clean", "02_analyse", "03_model", "04_visualise"), function(s) {
  v <- fromJSON(rd(s, "validation.json"))
  data.frame(stage = v$stage, checks = nrow(v$checks), passed = sum(v$checks$passed),
             result = if (v$passed) "pass" else "FAIL")
}))

approval <- if (isTRUE(start$auto)) "automatic (--auto, evaluation mode)" else
  if (length(start$approved) && any(start$approved != "")) paste("approved by analyst:", paste(start$approved, collapse = ", ")) else "none required"

lines <- c(
  sprintf("# %s", spec$analysis$question), "",
  sprintf("*%s · data extracted %s · run `%s`*", spec$analysis$disease, spec$data$cutoff_date, start$run_id), "",
  "## Key finding", "", verdict, "",
  sprintf("Reproduction number R = **%s** (95%% CI %s to %s), assuming a gamma generation interval with mean %s and SD %s days.",
          f2(R$estimate), f2(R$lower), f2(R$upper), spec$model$generation_interval$mean, spec$model$generation_interval$sd), "",
  "## Estimates", "",
  md_table(data.frame(parameter = est$parameter, estimate = f3(est$estimate),
                      `95% CI` = paste(f3(est$lower), "to", f3(est$upper)),
                      unit = est$unit, method = est$method, check.names = FALSE)), "",
  sprintf("Fit window %s to %s (%d days, %d cases); the last %d days before the cutoff were excluded because of reporting delay. Dispersion %s.",
          mrep$fit_window[1], mrep$fit_window[2], mrep$n_days, mrep$n_cases_in_window,
          spec$model$right_truncation_days, f2(mrep$dispersion)), "",
  if (length(mrep$warnings)) c("Model warnings:", "", paste("-", mrep$warnings), "") else "No model warnings.", "",
  "![Epicurve](../04_visualise/epicurve.png)", "",
  "![Growth fit](../04_visualise/growth_fit.png)", "",
  "## Cases", "",
  sprintf("%d cases (%d with onset date). First onset %s, last onset %s. Median age %s years.",
          smry$n_cases, smry$n_with_onset, smry$first_onset, smry$last_onset, smry$median_age), "",
  md_table(data.frame(district = names(smry$by_district), cases = unlist(smry$by_district))), "",
  "## Data cleaning", "",
  sprintf("%d raw rows → %d cases: %d duplicates removed (%d with conflicting values), %d rows excluded. %d automatic corrections or flags in total (row-level detail in `01_clean/flags.csv`).",
          crep$n_raw, crep$n_clean, crep$n_duplicates_removed, crep$n_conflicting_duplicates,
          crep$n_excluded, nrow(flags)), "",
  md_table(issue_tab), "",
  "## Validation and provenance", "",
  md_table(val), "",
  sprintf("- Spec: `%s` (md5 `%s`)", start$spec, start$spec_md5),
  sprintf("- Raw data: `%s` (md5 `%s`, unchanged by the pipeline)", start$raw_path, start$raw_md5),
  sprintf("- %s; human checkpoints: %s", start$r_version, approval),
  sprintf("- Full step log: `log.jsonl`"), "",
  "## Limitations", "",
  "- Growth rate assumes constant exponential growth within the fit window; changes in trend inside the window are not modelled.",
  "- Right truncation is handled by dropping recent days, not by a delay distribution (nowcasting).",
  "- R depends on the assumed generation interval; it is not estimated from these data.",
  "- Cases without onset date are excluded from the time series.")
writeLines(lines, file.path(out, "report.md"))

if (nzchar(Sys.which("pandoc"))) {
  ver <- package_version(sub("pandoc ", "", system2("pandoc", "--version", stdout = TRUE)[1]))
  embed <- if (ver >= "2.19") c("--standalone", "--embed-resources") else "--self-contained"
  system2("pandoc", c(shQuote(file.path(out, "report.md")), embed,
                      paste0("--resource-path=", shQuote(out)),
                      "--metadata", shQuote(paste0("title=", spec$analysis$id)),
                      "-o", shQuote(file.path(out, "report.html"))), stdout = FALSE, stderr = FALSE)
}
cat("report: written\n")
