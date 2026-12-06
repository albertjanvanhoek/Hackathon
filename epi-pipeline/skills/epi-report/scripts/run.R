#!/usr/bin/env Rscript
# epi-report: run folder -> 05_report/results.json (structured) -> report.md (+ report.html)
# The narrative is rendered ONLY from results.json, which holds aggregates, the verdict
# (derived by rule from the estimates and diagnostics), caveats and provenance.
# No row-level object is passed to the renderer.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "05_report"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
rd <- function(...) file.path(run_dir, ...)

# ---- 1. build results.json (aggregates only) ----------------------------------
manifest <- fromJSON(rd("manifest.json"))
crep <- fromJSON(rd("01_clean", "cleaning_report.json"))
smry <- fromJSON(rd("02_analyse", "summary.json"))
est  <- read.csv(rd("03_model", "estimates.csv"))
mrep <- fromJSON(rd("03_model", "model_report.json"))
Q    <- fromJSON(rd("00_protocol", "question.json"), simplifyVector = FALSE)
formal_sets <- c("spec", "learning", "protocol", "clean", "analyse", "model", "visualise")
manifest_cfg <- fromJSON(rd("manifest.json"), simplifyVector = FALSE)
z3_on <- is.null(manifest_cfg$components) || !identical(manifest_cfg$components$z3, FALSE)   # evaluation runs may disable Z3
if (!z3_on) formal_sets <- character()
formal <- lapply(formal_sets, function(s) {
  f <- fromJSON(rd("formal", paste0(s, ".json")), simplifyVector = FALSE)
  kinds <- vapply(f$obligations, `[[`, "", "kind")
  list(set = s, passed = isTRUE(f$passed), n_obligations = length(f$obligations),
       n_theorems = sum(kinds == "theorem"), solver = f$solver, file = paste0("formal/", s, ".smt2"))
})
approvals <- lapply(list.files(rd("approvals"), pattern = "\\.json$", full.names = TRUE),
                    function(p) { a <- fromJSON(p); a[c("stage", "approver", "time", "method")] })

r  <- est[est$parameter == "growth_rate", ]
du <- est[est$parameter %in% c("doubling_time", "halving_time"), ]
R  <- est[est$parameter == "R", ]
drift <- isTRUE(mrep$completeness_trend$drift)
verdict <- if (drift) "uncertain_observation" else if (r$lower > 0) "growing" else if (r$upper < 0) "declining" else "uncertain"

f2 <- function(x) ifelse(is.finite(x), formatC(x, format = "f", digits = 2), "infinite")
f3 <- function(x) ifelse(is.finite(x), formatC(x, format = "f", digits = 3), "Inf")
pct <- formatC(100 * abs(exp(r$estimate) - 1), format = "f", digits = 1)
headline <- switch(verdict,
  growing = sprintf("Recorded cases with a known onset date are increasing by about %s%% per day (doubling time %s days, 95%% CI %s to %s).",
                    pct, f2(du$estimate), f2(du$lower), f2(du$upper)),
  declining = sprintf("Recorded cases with a known onset date are decreasing by about %s%% per day (halving time %s days, 95%% CI %s to %s).",
                      pct, f2(du$estimate), f2(du$lower), f2(du$upper)),
  uncertain = "The trend in recorded cases with a known onset date is uncertain: the 95% confidence interval of the growth rate includes zero.",
  uncertain_observation = sprintf("Recorded cases with a known onset date changed by about %s%% per day, but the share of cases with a known onset date changed over the same period, so this trend may reflect reporting rather than transmission.", pct))
interpretation <- switch(verdict,
  uncertain_observation = "Do not interpret this as epidemic growth or decline without further analysis (for example by report date, or with a model of onset-date completeness).",
  uncertain = "No conclusion about the direction of the outbreak can be drawn from these data.",
  "This describes the outbreak itself only if case ascertainment and the share of cases with a known onset date were stable over the fit window; no change in onset-date completeness was detected.")

# hypothesis versus observation (v0.8): outcome by the fixed rule of 00_protocol/question.json
H <- Q$hypothesis
hyp_text <- c(
  supported = "Supported: the whole 95% interval of r lies inside the region the hypothesis states.",
  contradicted = "Contradicted: the whole 95% interval of r lies outside the region the hypothesis states.",
  inconclusive = "Inconclusive: the 95% interval of r lies partly inside and partly outside the region; these data neither support nor contradict the hypothesis.",
  not_assessable = "Not assessable: the share of cases with a known onset date changed over the fit window, so the estimate may reflect reporting.")
hypothesis <- if (!isTRUE(H$present)) list(present = FALSE, outcome = "none") else {
  k <- H$region$kind; a <- H$region$a; b <- H$region$b; lo <- r$lower; hi <- r$upper
  inside <- switch(k, at_least = lo >= a, at_most = hi <= a, between = a <= lo && hi <= b, outside = hi < a || lo > b)
  disjoint <- switch(k, at_least = hi < a, at_most = lo > a, between = hi < a || lo > b, outside = a <= lo && hi <= b)
  outcome <- if (drift) "not_assessable" else if (inside) "supported" else if (disjoint) "contradicted" else "inconclusive"
  list(present = TRUE, id = H$id, version = H$version, statement = H$statement, rationale = H$rationale,
       region = H$region, region_text = H$region_text, content = H$content, revises = H$revises, accounts_for = H$accounts_for,
       estimate = r$estimate, lower = r$lower, upper = r$upper, outcome = outcome, outcome_text = unname(hyp_text[outcome]))
}

op <- Q$population$operational
results <- list(
  run_id = manifest$run_id, mode = manifest$mode, question = spec$analysis$question,
  research_question = list(
    text = Q$text,
    population = Q$population$description,
    population_operational = sprintf("districts: %s; sex: %s; age: %s",
      if (isTRUE(op$districts_all)) "all" else paste(unlist(op$districts), collapse = ", "),
      if (isTRUE(op$sex_all)) "all" else paste(unlist(op$sex), collapse = ", "),
      if (isTRUE(op$age_all)) "all" else paste(unlist(op$age_range), collapse = " to ")),
    exposure = Q$exposure$description, comparator = Q$comparator$description, outcome = Q$outcome$description,
    effect_measure = Q$effect_measure$id, time_frame_end = Q$time_frame$end),
  formal = formal,
  disease = spec$analysis$disease, cutoff_date = spec$data$cutoff_date,
  estimand = mrep$estimand, verdict = verdict, headline = headline, interpretation = interpretation,
  hypothesis = hypothesis,
  estimates = est, fit = mrep[c("fit_window", "n_days", "n_cases_in_window", "right_truncation_days", "dispersion")],
  completeness_trend = mrep$completeness_trend, caveats = c(mrep$warnings, mrep$assumptions),
  cases = list(n_cases = smry$n_cases, n_with_onset = smry$n_with_onset, first_onset = smry$first_onset,
               last_onset = smry$last_onset, median_age = smry$median_age, by_district = smry$by_district),
  cleaning = crep[c("n_raw", "n_clean", "n_duplicates_removed", "n_conflicting_duplicates", "n_excluded",
                    "n_transformations", "n_flags", "flags_by_issue")],
  provenance = list(spec_md5 = manifest$spec_md5, raw_md5 = manifest$raw_md5, code_digest = manifest$code_digest,
                    git = manifest$git, r_version = manifest$r_version, packages = manifest$packages),
  approvals = approvals,
  figures = c("../04_visualise/epicurve.png", "../04_visualise/growth_fit.png"))
write_json(results, file.path(out, "results.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, dataframe = "rows")

# ---- 2. render report.md from results.json only -----------------------------------
res <- fromJSON(file.path(out, "results.json"))
md_table <- function(df) c(paste("|", paste(names(df), collapse = " | "), "|"),
                           paste("|", paste(rep("---", ncol(df)), collapse = " | "), "|"),
                           apply(df, 1, function(x) paste("|", paste(x, collapse = " | "), "|")))
e <- res$estimates
issues <- res$cleaning$flags_by_issue
approval_lines <- if (res$mode == "evaluation") "- Evaluation run: checkpoints skipped, no human approval." else
  if (length(res$approvals)) sprintf("- Approved: %s by %s at %s (%s)", res$approvals$stage, res$approvals$approver,
                                     res$approvals$time, res$approvals$method) else "- No checkpoints in this run."
rq <- res$research_question
fm <- res$formal
lines <- c(
  sprintf("# %s", res$question), "",
  sprintf("*%s; data extracted %s; run `%s`*", res$disease, res$cutoff_date, res$run_id), "",
  "## Research question", "", rq$text, "",
  md_table(data.frame(element = c("Population", "Exposure", "Comparator", "Outcome", "Effect measure"),
                      definition = c(sprintf("%s (%s)", rq$population, rq$population_operational), rq$exposure,
                                     rq$comparator, rq$outcome, sprintf("`%s`, time frame ending %s", rq$effect_measure, rq$time_frame_end)))), "",
  "Full protocol, fixed before data processing: `00_protocol/protocol.md`.", "",
  "## Key finding", "", res$headline, "", res$interpretation, "",
  sprintf("What was estimated: %s.", res$estimand), "",
  "## Hypothesis versus observation", "",
  if (isTRUE(res$hypothesis$present)) c(
    sprintf("Stated before the data (%s, version %d): %s", res$hypothesis$id, res$hypothesis$version, res$hypothesis$statement), "",
    sprintf("Region: %s. Rationale: %s", res$hypothesis$region_text, res$hypothesis$rationale), "",
    sprintf("Observed: r = %s per day (95%% CI %s to %s).", f3(res$hypothesis$estimate), f3(res$hypothesis$lower), f3(res$hypothesis$upper)), "",
    sprintf("**Outcome:** %s", res$hypothesis$outcome_text), "",
    "This assesses a statement about recorded cases with a known onset date, not about the outbreak itself.", "") else
    c("No hypothesis was stated before the data; this analysis is descriptive.", ""),
  "## Estimates", "",
  md_table(data.frame(parameter = e$parameter, estimate = f3(e$estimate),
                      `95% CI` = paste(f3(e$lower), "to", f3(e$upper)), unit = e$unit, method = e$method,
                      check.names = FALSE)), "",
  sprintf("Fit window %s to %s (%d days, %d cases with onset date); the last %d days before the cutoff were excluded because of reporting delay.",
          res$fit$fit_window[1], res$fit$fit_window[2], res$fit$n_days, res$fit$n_cases_in_window, res$fit$right_truncation_days),
  if (isTRUE(res$completeness_trend$assessable))
    sprintf("Share of cases with a known onset date over the window (by report week): %.0f%% to %.0f%%.",
            100 * res$completeness_trend$first_prop, 100 * res$completeness_trend$last_prop) else
    "Onset-date completeness over the window could not be assessed.", "",
  "![Epicurve](../04_visualise/epicurve.png)", "", "![Growth fit](../04_visualise/growth_fit.png)", "",
  "## Caveats and assumptions", "", paste("-", res$caveats), "",
  "## Cases", "",
  sprintf("%d cases, of which %d with a known onset date. First onset %s, last onset %s. Median age %s years.",
          res$cases$n_cases, res$cases$n_with_onset, res$cases$first_onset, res$cases$last_onset, res$cases$median_age), "",
  md_table(data.frame(district = names(res$cases$by_district), cases = unlist(res$cases$by_district))), "",
  "## Data cleaning", "",
  sprintf("%d raw rows to %d cases: %d duplicates removed (%d with conflicting values), %d rows excluded. %d transformations are recorded in `01_clean/ledger.csv`; %d anomalies were flagged for review in `01_clean/flags.csv`.",
          res$cleaning$n_raw, res$cleaning$n_clean, res$cleaning$n_duplicates_removed,
          res$cleaning$n_conflicting_duplicates, res$cleaning$n_excluded, res$cleaning$n_transformations, res$cleaning$n_flags), "",
  if (length(issues)) md_table(data.frame(flag = names(issues), n = unlist(issues))) else "No anomalies flagged.", "",
  "## Formal verification", "",
  if (length(fm)) c(
  "Proof obligations discharged with Z3 for every step so far (SMT-LIB instances in `formal/`, re-runnable with `z3`):", "",
  md_table(data.frame(set = fm$set, obligations = as.character(fm$n_obligations), theorems = as.character(fm$n_theorems),
                      result = ifelse(fm$passed, "all discharged", "FAILED"))), "",
  sprintf("Solver: %s. The obligations of this report (verdict and claims licensed by the evidence) and of the FAIR package are discharged after it is written: `formal/report.json`, `formal/package.json`.",
          fm$solver[1]), "") else c(
  "Not run: Z3 was disabled in this evaluation run (`manifest.json`: components). Nothing in this report was formally verified.", ""),
  "## Provenance", "",
  sprintf("- Input data md5 `%s`, spec md5 `%s` (snapshots in `input/`, verified by the harness after every stage)",
          res$provenance$raw_md5, res$provenance$spec_md5),
  sprintf("- Code digest `%s`; git %s%s", res$provenance$code_digest, res$provenance$git$commit,
          if (isTRUE(res$provenance$git$dirty)) " (uncommitted changes)" else ""),
  sprintf("- %s; packages: %s", res$provenance$r_version,
          paste(names(res$provenance$packages), unlist(res$provenance$packages), collapse = ", ")),
  approval_lines, "- Full manifest: `manifest.json`; step log: `log.jsonl`")
writeLines(lines, file.path(out, "report.md"))

# ---- 3. optional HTML; a failed conversion fails the stage -------------------------
if (nzchar(Sys.which("pandoc"))) {
  ver <- package_version(sub("pandoc ", "", system2("pandoc", "--version", stdout = TRUE)[1]))
  embed <- if (ver >= "2.19") c("--standalone", "--embed-resources") else "--self-contained"
  rc <- system2("pandoc", c(shQuote(file.path(out, "report.md")), embed, paste0("--resource-path=", shQuote(out)),
                            "--metadata", shQuote(paste0("title=", spec$analysis$id)),
                            "-o", shQuote(file.path(out, "report.html"))), stdout = FALSE, stderr = FALSE)
  if (rc != 0) stop("pandoc failed with status ", rc)
}
cat(sprintf("report: verdict = %s; hypothesis: %s\n", verdict, hypothesis$outcome))
