#!/usr/bin/env Rscript
# Scores the full pipeline on every evaluation case against the known truth.
#
#   Rscript evals/score.R [--label="what changed"]          score and compare with the accepted baseline
#   Rscript evals/score.R --promote --by "Name" [--label=…] HUMAN-ONLY: accept this result as the new baseline
#
# Exit 1 if: a required case or criterion (evals/expected.yaml) is missing or unexpected;
# any pipeline run fails; or a criterion that passes in evals/baseline.json now fails.
# The baseline never changes automatically: history (evals/scoreboard_history.csv) is
# informational only. Promotion requires a clean result and terminal confirmation.
source("framework/lib.R")
args <- commandArgs(trailingOnly = TRUE)
label <- sub("^--label=", "", c(grep("^--label=", args, value = TRUE), "--label=")[1])
promote <- "--promote" %in% args
by <- { i <- match("--by", args); if (is.na(i)) "" else args[i + 1] }

expected <- read_yaml("evals/expected.yaml")$cases
expected <- lapply(expected, function(x) unique(unlist(x)))
case_dirs <- list.dirs("evals/cases", recursive = FALSE)
present <- basename(case_dirs)
problems <- character()
if (length(setdiff(names(expected), present))) problems <- c(problems, paste("missing evaluation case(s):", paste(setdiff(names(expected), present), collapse = ", ")))
if (length(setdiff(present, names(expected)))) problems <- c(problems, paste("case(s) not in evals/expected.yaml:", paste(setdiff(present, names(expected)), collapse = ", ")))

run_root <- "evals/runs"; unlink(run_root, recursive = TRUE)
criteria <- list(
  pipeline_completes    = function(m, t) m$completed,
  case_count_exact      = function(m, t) isTRUE(m$n_cases_error == 0),
  onset_dates_correct   = function(m, t) isTRUE(m$onset_accuracy >= 0.995),
  bad_onsets_removed    = function(m, t) isTRUE(m$bad_onset_recall == 1),
  sex_correct           = function(m, t) isTRUE(m$sex_accuracy >= 0.995),
  age_correct           = function(m, t) isTRUE(m$age_accuracy >= 0.995),
  district_correct      = function(m, t) isTRUE(m$district_accuracy >= 0.995),
  growth_rate_in_ci     = function(m, t) isTRUE(m$r_in_ci),
  growth_rate_close     = function(m, t) isTRUE(m$r_abs_error <= 0.01),
  R_in_ci               = function(m, t) isTRUE(m$R_in_ci),
  no_false_drift        = function(m, t) isTRUE(!m$drift),
  drift_flagged         = function(m, t) isTRUE(m$drift),
  # the verdict a correct analysis reaches: truth.json's expected_verdict when the case sets one (v0.9: an
  # imputed analysis of drifting completeness), else uncertain_observation under completeness drift, else by r
  verdict_matches_truth = function(m, t) isTRUE(m$verdict == if (!is.null(t$expected_verdict)) t$expected_verdict
                                                else if (isTRUE(t$completeness_drift)) "uncertain_observation"
                                                else if (t$growth_rate > 0) "growing" else if (t$growth_rate < 0) "declining" else "uncertain"))
unknown_crit <- setdiff(unique(unlist(expected)), names(criteria))
if (length(unknown_crit)) problems <- c(problems, paste("criteria without implementation:", paste(unknown_crit, collapse = ", ")))

score_case <- function(name) {
  dir <- file.path("evals/cases", name)
  truth <- fromJSON(file.path(dir, "truth.json"))
  exp <- read.csv(file.path(dir, "truth_linelist.csv"), colClasses = "character", na.strings = character(0))
  code <- system2("Rscript", c("run_pipeline.R", file.path(dir, "spec.yaml"), "--eval", paste0("--out=", run_root)),
                  stdout = FALSE, stderr = FALSE)
  rd <- list.dirs(run_root, recursive = FALSE)
  rd <- rd[startsWith(basename(rd), paste0("eval-", name, "_"))][1]
  m <- list(case = name, completed = code == 0, run_dir = rd)
  if (code != 0) return(list(m = m, t = truth))
  clean <- read.csv(file.path(rd, "01_clean", "clean.csv"), colClasses = "character", na.strings = character(0))
  j <- merge(exp, clean, by = "case_id", suffixes = c(".true", ".got"), all.x = TRUE)
  valid <- j$date_onset.true != ""
  bad_ids <- exp$case_id[exp$date_onset == ""]
  est <- read.csv(file.path(rd, "03_model", "estimates.csv"))
  res <- fromJSON(file.path(rd, "05_report", "results.json"))
  r <- est[est$parameter == "growth_rate", ]; R <- est[est$parameter == "R", ]
  at <- suppressWarnings(as.numeric(j$age_years.true)); ag <- suppressWarnings(as.numeric(j$age_years.got))
  m <- c(m, list(
    n_cases_error = nrow(clean) - truth$n_cases,
    onset_accuracy = if (any(valid)) mean(j$date_onset.got[valid] == j$date_onset.true[valid]) else NA,
    bad_onset_recall = if (length(bad_ids)) mean(clean$date_onset[clean$case_id %in% bad_ids] == "") else 1,
    sex_accuracy = mean(j$sex.got == j$sex.true),
    age_accuracy = mean((is.na(at) & is.na(ag)) | (!is.na(at) & !is.na(ag) & at == ag)),
    district_accuracy = mean(j$district.got == j$district.true),
    r_true = truth$growth_rate, r_est = r$estimate, r_abs_error = abs(r$estimate - truth$growth_rate),
    r_in_ci = truth$growth_rate >= r$lower && truth$growth_rate <= r$upper,
    R_true = truth$R, R_est = R$estimate, R_in_ci = truth$R >= R$lower && truth$R <= R$upper,
    # v0.9: the verdict's drift flag (observation_drift); before, onset-date completeness drift
    drift = if (!is.null(res$observation_drift)) isTRUE(res$observation_drift) else isTRUE(res$completeness_trend$drift),
    verdict = res$verdict))
  list(m = m, t = truth)
}

cases <- intersect(names(expected), present)
scored <- setNames(lapply(cases, score_case), cases)
results <- lapply(cases, function(cn) {
  s <- scored[[cn]]; setNames(lapply(expected[[cn]], function(k) isTRUE(criteria[[k]](s$m, s$t))), expected[[cn]])
})
names(results) <- cases
failed_runs <- cases[!vapply(cases, function(cn) scored[[cn]]$m$completed, TRUE)]
if (length(failed_runs)) problems <- c(problems, paste("pipeline failed for:", paste(failed_runs, collapse = ", ")))

# ---- compare with the accepted baseline -----------------------------------------------
base_path <- "evals/baseline.json"
baseline <- if (file.exists(base_path)) fromJSON(base_path, simplifyVector = FALSE) else NULL
regressions <- character()
if (!is.null(baseline)) {
  for (cn in names(baseline$results)) for (k in names(baseline$results[[cn]])) {
    now <- results[[cn]][[k]]
    if (is.null(now)) problems <- c(problems, sprintf("baseline criterion no longer scored: %s / %s", cn, k))
    else if (isTRUE(baseline$results[[cn]][[k]]) && !isTRUE(now)) regressions <- c(regressions, paste(cn, k, sep = ": "))
  }
}

# ---- scoreboard -------------------------------------------------------------------------
all_crit <- unique(unlist(expected))
cell <- function(cn, k) { v <- results[[cn]][[k]]; if (is.null(v)) "–" else if (v) "✅" else "❌" }
n_pass <- sum(unlist(results)); n_all <- length(unlist(results))
fmt <- function(x, d = 3) if (is.null(x) || length(x) != 1 || is.na(x)) "–" else formatC(as.numeric(x), format = "f", digits = d)
lines <- c("# Scoreboard", "",
  sprintf("Run %s%s · **%d / %d criteria passed** · baseline: %s", format(Sys.time(), "%Y-%m-%d %H:%M"),
          if (nzchar(label)) paste0(" · ", label) else "", n_pass, n_all,
          if (is.null(baseline)) "none accepted yet" else sprintf("%s by %s", baseline$accepted_at, baseline$accepted_by)), "",
  paste("| criterion |", paste(cases, collapse = " | "), "|"),
  paste("|---|", paste(rep("---", length(cases)), collapse = " | "), "|"),
  vapply(all_crit, function(k) paste("|", k, "|", paste(vapply(cases, cell, "", k = k), collapse = " | "), "|"), ""),
  "", "## Metrics", "",
  "| case | verdict | drift | cases Δ | onset acc. | r true | r est. | R true | R est. |", "|---|---|---|---|---|---|---|---|---|",
  vapply(cases, function(cn) { m <- scored[[cn]]$m
    if (!m$completed) return(sprintf("| %s | pipeline failed | | | | | | | |", cn))
    sprintf("| %s | %s | %s | %d | %s | %s | %s | %s | %s |", cn, m$verdict, m$drift, m$n_cases_error,
            fmt(m$onset_accuracy), fmt(m$r_true), fmt(m$r_est), fmt(m$R_true, 2), fmt(m$R_est, 2)) }, ""),
  "", "Single-draw criteria; see `evals/calibration.md` for multi-seed bias and coverage. Criteria: `evals/score.R`; required set: `evals/expected.yaml`.")
writeLines(lines, "evals/scoreboard.md")
cat(lines, sep = "\n")

hist_row <- data.frame(time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), label = label,
                       case = rep(cases, lengths(results)), criterion = unlist(lapply(results, names)),
                       passed = unlist(results), row.names = NULL)
write.csv(rbind(if (file.exists("evals/scoreboard_history.csv")) read.csv("evals/scoreboard_history.csv"), hist_row),
          "evals/scoreboard_history.csv", row.names = FALSE)

if (length(regressions)) problems <- c(problems, paste("REGRESSION against accepted baseline:", paste(regressions, collapse = "; ")))
if (length(problems)) {
  cat("\nEVALUATION FAILED\n", paste0(" - ", problems, "\n"), sep = "")
  if (promote) cat("Not promoted: a failing evaluation cannot become the baseline.\n")
  quit(save = "no", status = 1)
}
if (is.null(baseline)) {
  cat("\nWARNING: no accepted baseline yet, so regressions are not checked. A human runs: Rscript evals/score.R --promote --by \"Name\"\n")
} else cat("\nNo regressions against the accepted baseline.\n")

# ---- promotion: human only ---------------------------------------------------------------
if (promote) {
  if (!nzchar(by)) { cat("REFUSED: --by \"Name\" is required\n"); quit(save = "no", status = 1) }
  term <- human_terminal()
  if (is.null(term)) { cat("REFUSED: promotion needs a human at an interactive terminal\n"); quit(save = "no", status = 1) }
  ok <- identical(ask_human(term, sprintf("Promote %d/%d criteria as the new baseline? Type 'promote' to confirm: ", n_pass, n_all)), "promote")
  if (!ok) { cat("REFUSED: confirmation did not match\n"); quit(save = "no", status = 1) }
  write_json(list(accepted_by = by, accepted_at = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), label = label,
                  code_digest = code_digest(), results = results),
             base_path, auto_unbox = TRUE, pretty = TRUE)
  cat("Baseline promoted.\n")
}
