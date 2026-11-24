#!/usr/bin/env Rscript
# Runs the full pipeline on every evaluation case and scores it against the known truth.
# Run from the epi-pipeline/ folder:   Rscript evals/score.R [--label="what changed"]
# Writes evals/scoreboard.md and appends to evals/scoreboard_history.csv.
# Exits with status 1 if any criterion that passed in the previous scored run now fails
# (the ratchet: an improvement only counts if nothing else gets worse).
suppressPackageStartupMessages({ library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
label <- sub("^--label=", "", c(grep("^--label=", args, value = TRUE), "--label=")[1])

cases <- list.dirs("evals/cases", recursive = FALSE)
if (!length(cases)) stop("No cases found. Run: Rscript evals/simulate.R")
run_root <- "evals/runs"; unlink(run_root, recursive = TRUE)

criteria <- list(   # name = function(metrics) -> TRUE/FALSE
  pipeline_completes   = function(m) m$completed,
  case_count_exact     = function(m) isTRUE(m$n_cases_error == 0),
  onset_dates_correct  = function(m) isTRUE(m$onset_accuracy >= 0.995),
  bad_onsets_removed   = function(m) isTRUE(m$bad_onset_recall == 1),
  sex_correct          = function(m) isTRUE(m$sex_accuracy >= 0.995),
  age_correct          = function(m) isTRUE(m$age_accuracy >= 0.995),
  district_correct     = function(m) isTRUE(m$district_accuracy >= 0.995),
  growth_rate_in_ci    = function(m) isTRUE(m$r_in_ci),
  growth_rate_close    = function(m) isTRUE(m$r_abs_error <= 0.01),
  R_in_ci              = function(m) isTRUE(m$R_in_ci))

score_case <- function(case_dir) {
  name  <- basename(case_dir)
  truth <- fromJSON(file.path(case_dir, "truth.json"))
  exp   <- read.csv(file.path(case_dir, "truth_linelist.csv"), colClasses = "character",
                    na.strings = character(0))
  code <- system2("Rscript", c("run_pipeline.R", file.path(case_dir, "spec.yaml"), "--auto",
                               paste0("--out=", run_root)), stdout = FALSE, stderr = FALSE)
  run_dir <- list.dirs(run_root, recursive = FALSE)
  run_dir <- run_dir[startsWith(basename(run_dir), paste0(name, "_"))][1]
  m <- list(case = name, completed = code == 0, run_dir = run_dir)
  if (code != 0) return(m)

  clean <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character",
                    na.strings = character(0))
  j <- merge(exp, clean, by = "case_id", suffixes = c(".true", ".got"), all.x = TRUE)
  valid_onset <- j$date_onset.true != ""
  bad_ids <- exp$case_id[exp$date_onset == ""]
  est <- read.csv(file.path(run_dir, "03_model", "estimates.csv"))
  r <- est[est$parameter == "growth_rate", ]; R <- est[est$parameter == "R", ]
  age_true <- suppressWarnings(as.numeric(j$age_years.true))
  age_got  <- suppressWarnings(as.numeric(j$age_years.got))
  c(m, list(
    n_cases_error     = nrow(clean) - truth$n_cases,
    onset_accuracy    = mean(j$date_onset.got[valid_onset] == j$date_onset.true[valid_onset], na.rm = FALSE),
    bad_onset_recall  = if (length(bad_ids)) mean(clean$date_onset[clean$case_id %in% bad_ids] == "") else 1,
    sex_accuracy      = mean(j$sex.got == j$sex.true),
    age_accuracy      = mean((is.na(age_true) & is.na(age_got)) | (!is.na(age_true) & !is.na(age_got) & age_true == age_got)),
    district_accuracy = mean(j$district.got == j$district.true),
    r_true = truth$growth_rate, r_est = r$estimate,
    r_abs_error = abs(r$estimate - truth$growth_rate),
    r_in_ci = truth$growth_rate >= r$lower && truth$growth_rate <= r$upper,
    R_true = truth$R, R_est = R$estimate,
    R_in_ci = truth$R >= R$lower && truth$R <= R$upper))
}

results <- lapply(cases, score_case)
passed <- t(sapply(results, function(m) sapply(criteria, function(f) isTRUE(f(m)))))
rownames(passed) <- sapply(results, `[[`, "case")

# scoreboard -------------------------------------------------------------------
fmt <- function(x, d = 3) if (is.null(x)) "–" else formatC(x, format = "f", digits = d)
mark <- function(b) if (b) "✅" else "❌"
total <- sum(passed); n_crit <- length(passed)
lines <- c("# Scoreboard", "",
  sprintf("Run %s%s · **%d / %d criteria passed** (%.0f%%)", format(Sys.time(), "%Y-%m-%d %H:%M"),
          if (nzchar(label)) paste0(" · ", label) else "", total, n_crit, 100 * total / n_crit), "",
  paste("| criterion |", paste(rownames(passed), collapse = " | "), "|"),
  paste("|---|", paste(rep("---", nrow(passed)), collapse = " | "), "|"),
  vapply(colnames(passed), function(cn)
    paste("|", cn, "|", paste(vapply(passed[, cn], mark, ""), collapse = " | "), "|"), ""),
  "", "## Metrics", "",
  "| case | cases Δ | onset acc. | bad onsets removed | sex acc. | age acc. | district acc. | r true | r est. | R true | R est. |",
  "|---|---|---|---|---|---|---|---|---|---|---|",
  vapply(results, function(m) paste("|", m$case, "|",
    if (!m$completed) "pipeline failed | | | | | | | | | |" else paste(
      m$n_cases_error, fmt(m$onset_accuracy), fmt(m$bad_onset_recall), fmt(m$sex_accuracy),
      fmt(m$age_accuracy), fmt(m$district_accuracy), fmt(m$r_true), fmt(m$r_est),
      fmt(m$R_true, 2), fmt(m$R_est, 2), sep = " | "), "|"), ""),
  "", "Criteria are defined in `evals/score.R`. Each failing cell is a concrete improvement target.")
writeLines(lines, "evals/scoreboard.md")
cat(lines, sep = "\n")

# history and ratchet -----------------------------------------------------------
hist_path <- "evals/scoreboard_history.csv"
long <- data.frame(time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), label = label,
                   case = rep(rownames(passed), ncol(passed)),
                   criterion = rep(colnames(passed), each = nrow(passed)),
                   passed = as.vector(passed))
regressions <- character()
h <- NULL
if (file.exists(hist_path)) {
  h <- read.csv(hist_path, stringsAsFactors = FALSE)
  last <- h[h$time == max(h$time), ]
  k <- merge(last, long, by = c("case", "criterion"), suffixes = c(".prev", ".now"))
  bad <- k[k$passed.prev & !k$passed.now, ]
  regressions <- paste(bad$case, bad$criterion, sep = ": ")
}
write.csv(rbind(h, long), hist_path, row.names = FALSE)
if (length(regressions)) {
  cat("\nREGRESSION — previously passing criteria now fail:\n", paste(" -", regressions, collapse = "\n"), "\n")
  quit(save = "no", status = 1)
}
cat("\nNo regressions against the previous scored run.\n")
