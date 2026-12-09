# Adversarial probes: each one breaks something on purpose in a disposable copy of the
# pipeline and asserts that the framework notices. Ids are referenced from SKILL.md files
# ("## Failure probes") and checked by framework/lint_skills.R.
# Finding ids (F01–F12) refer to the adversarial review of 24 Nov 2026.
#
# A probe function runs with the working directory set to the copy and returns
# list(ok = TRUE/FALSE, detail = "...").

EVAL_SPEC  <- "evals/cases/clean_growth/spec.yaml"
REAL_SPEC  <- "specs/example_outbreak.yaml"
inject <- function(script, code) cat("\n", paste(code, collapse = "\n"), "\n", file = script, append = TRUE, sep = "")
stage_of_contract <- function(stage) { cs <- yaml::read_yaml("contracts.yaml")$stages; cs[[match(stage, vapply(cs, `[[`, "", "name"))]] }
stage_script <- function(stage, kind = "run") file.path(stage_of_contract(stage)$skill, "scripts", paste0(kind, ".R"))
edit_spec <- function(path, fn) { s <- yaml::read_yaml(path); yaml::write_yaml(fn(s), path) }
# Replaces a stage validator with one that passes every required check. Used by the formal_*
# probes to show that Z3 catches an error on its own, even when the validator is broken.
fake_validator <- function(stage) {
  st <- stage_of_contract(stage); ids <- unlist(st$required_checks)
  writeLines(c("a <- commandArgs(TRUE)", sprintf("ids <- c(%s)", paste0('"', ids, '"', collapse = ", ")),
               sprintf(paste0('jsonlite::write_json(list(stage = "%s", nonce = Sys.getenv("EPI_VALIDATION_NONCE"), passed = TRUE,',
                              ' checks = lapply(ids, function(i) list(id = i, passed = TRUE, detail = "fake"))),',
                              ' file.path(a[2], "%s", "validation.json"), auto_unbox = TRUE)'), stage, st$dir)),
             stage_script(stage, "validate"))
}
expect_formal_fail <- function(res, stage, obligation) {
  d <- paste(res$status$details, collapse = " | ")
  ok <- res$code == 1 && identical(res$status$status, "failed") && !(stage %in% res$status$completed_stages) &&
    grepl("formal verification", res$status$message %||% "") && grepl(obligation, d, fixed = TRUE)
  list(ok = ok, detail = sprintf("exit %d, status %s; %s", res$code, res$status$status, substr(d, 1, 160)))
}
expect_fail_at <- function(res, stage, status = "failed") {
  ok <- res$code == c(failed = 1, integrity_failure = 3)[[status]] && identical(res$status$status, status) &&
    !(stage %in% res$status$completed_stages)
  list(ok = ok, detail = sprintf("exit %d, status %s, completed: %s; %s", res$code, res$status$status,
                                 paste(res$status$completed_stages, collapse = ","), paste(res$status$details, collapse = " | ")))
}

# ---- evaluation ratchet (F01) --------------------------------------------------------
probe("score_retry_broken", stage = "evals", finding = "F01", "a broken pipeline keeps failing the evaluation on retry", function() {
  inject(stage_script("clean"), 'stop("probe: broken stage")')
  a <- run_r("evals/score.R"); b <- run_r("evals/score.R")
  list(ok = a$code == 1 && b$code == 1, detail = sprintf("first exit %d, second exit %d", a$code, b$code))
})
probe("score_removed_case", stage = "evals", finding = "F01", "removing a required evaluation case fails the evaluation", function() {
  unlink("evals/cases/declining", recursive = TRUE)
  a <- run_r("evals/score.R")
  list(ok = a$code == 1 && any(grepl("missing evaluation case", a$out)), detail = sprintf("exit %d", a$code))
})

# ---- authoritative validation (F03) -----------------------------------------------------
probe("validator_missing_json", stage = "harness", finding = "F03", "validator exits 0 without validation.json", function() {
  writeLines("quit(save = 'no', status = 0)", stage_script("report", "validate"))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})
probe("validator_false_verdict", stage = "harness", finding = "F03", "validator writes passed=false but exits 0", function() {
  writeLines(c('jsonlite::write_json(list(stage = "report", nonce = Sys.getenv("EPI_VALIDATION_NONCE"), passed = FALSE,',
               '  checks = list(list(id = "verdict_recomputed", passed = FALSE, detail = ""))),',
               '  file.path(commandArgs(TRUE)[2], "05_report", "validation.json"), auto_unbox = TRUE)',
               'quit(save = "no", status = 0)'), stage_script("report", "validate"))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})
probe("validator_stale_json", stage = "harness", finding = "F03", "validation.json with a wrong nonce is rejected", function() {
  inject(stage_script("report", "validate"), "") # keep file valid
  src <- readLines(stage_script("report", "validate"))
  src <- sub('V$finish()', 'Sys.setenv(EPI_VALIDATION_NONCE = "stale"); V$finish()', src, fixed = TRUE)
  writeLines(src, stage_script("report", "validate"))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})
probe("contract_column_violation", stage = "analyse", finding = "F04", "an output column renamed violates the contract", function() {
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "incidence_daily.csv")); names(x)[2] <- "n"',
                                    'write.csv(x, file.path(out, "incidence_daily.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "analyse")
})

# ---- independent validators (F04, F11) -----------------------------------------------------
probe("clean_drop_case", stage = "clean", finding = "F04", "a deleted case with adjusted self-reported counts", function() {
  inject(stage_script("clean"), c('x <- read.csv(file.path(out, "clean.csv"), colClasses = "character")',
    'write.csv(x[-nrow(x), ], file.path(out, "clean.csv"), row.names = FALSE)',
    'j <- jsonlite::fromJSON(file.path(out, "cleaning_report.json")); j$n_clean <- j$n_clean - 1; j$n_raw <- j$n_raw - 1',
    'jsonlite::write_json(j, file.path(out, "cleaning_report.json"), auto_unbox = TRUE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "clean")
})
probe("clean_silent_normalisation", stage = "clean", finding = "F11", "transformations missing from the ledger", function() {
  inject(stage_script("clean"), c('l <- read.csv(file.path(out, "ledger.csv"), colClasses = "character")',
    'write.csv(l[l$rule != "map_sex_code", ], file.path(out, "ledger.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "clean")
})
probe("analyse_reverse_daily", stage = "analyse", finding = "F04", "daily counts reversed, total unchanged", function() {
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "incidence_daily.csv")); x$cases <- rev(x$cases)',
                                    'write.csv(x, file.path(out, "incidence_daily.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "analyse")
})
probe("analyse_reverse_weekly", stage = "analyse", finding = "F04", "weekly counts reversed, labels kept", function() {
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "incidence_weekly.csv")); x$cases <- rev(x$cases)',
                                    'write.csv(x, file.path(out, "incidence_weekly.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "analyse")
})

# ---- model (F05, F08) ---------------------------------------------------------------------
probe("model_fabricated_R", stage = "model", finding = "F08", "invented R and negative doubling time", function() {
  inject(stage_script("model"), c('e <- read.csv(file.path(out, "estimates.csv"))',
    'e[e$parameter == "R", c("estimate", "lower", "upper")] <- c(100, 99, 101)',
    'e[e$parameter %in% c("doubling_time", "halving_time"), c("estimate", "lower", "upper")] <- c(-5, -6, -4)',
    'write.csv(e, file.path(out, "estimates.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "model")
})
probe("model_halving_crosses_zero", stage = "model", finding = "F05", "duration intervals for every sign pattern of the growth interval", function() {
  source("skills/epi-model/scripts/model_core.R", local = TRUE)
  cases <- list(c(-0.0085035, -0.0182509, 0.00124392), c(0.05, 0.03, 0.07), c(-0.05, -0.07, -0.03),
                c(0.01, -0.01, 0.03), c(-0.01, -0.03, 0.01), c(0.02, 0, 0.04), c(-0.02, -0.04, 0), c(0, -0.01, 0.01))
  bad <- Filter(function(x) { d <- duration_from_r(x[1], x[2], x[3])
    !(d$lower > 0 && d$lower <= d$estimate && d$estimate <= d$upper) }, cases)
  d <- duration_from_r(-0.0085035, -0.0182509, 0.00124392)
  list(ok = !length(bad) && abs(d$lower - 37.979) < 0.01 && is.infinite(d$upper),
       detail = sprintf("%d bad patterns; review example gives [%.3f, %s]", length(bad), d$lower, d$upper))
})
probe("spec_invalid_method", stage = "model", finding = "F08", "unsupported model.method is rejected before running", function() {
  s <- yaml::read_yaml(EVAL_SPEC); s$model$method <- "not_an_implemented_method"; yaml::write_yaml(s, EVAL_SPEC)
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("model.method", r$out)), detail = sprintf("exit %d", r$code))
})
probe("spec_negative_gi_sd", stage = "model", finding = "F08", "negative generation-interval SD is rejected", function() {
  s <- yaml::read_yaml(EVAL_SPEC); s$model$generation_interval$sd <- -2; yaml::write_yaml(s, EVAL_SPEC)
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("generation_interval.sd", r$out)), detail = sprintf("exit %d", r$code))
})

# ---- presentation and claims (F07, F09, F10) -------------------------------------------------
probe("visualise_garbage_png", stage = "visualise", finding = "F09", "figures replaced by text", function() {
  inject(stage_script("visualise"), c('for (f in c("epicurve.png", "growth_fit.png")) writeLines(rep(strrep("x", 99), 101), file.path(out, f))'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "visualise")
})
probe("report_false_headline", stage = "report", finding = "F09", "headline flipped to the opposite direction", function() {
  inject(stage_script("report"), c('m <- readLines(file.path(out, "report.md")); k <- match("## Key finding", m)',
    'm[k + 2] <- sub("increasing", "decreasing", m[k + 2]); writeLines(m, file.path(out, "report.md"))'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})
probe("report_extra_R", stage = "report", finding = "F09", "an invented R value added to the text", function() {
  inject(stage_script("report"), 'cat("\\nUpdated estimate: R = 999.123\\n", file = file.path(out, "report.md"), append = TRUE)')
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})
set_id <- function(new_id) {
  raw <- read.csv("evals/cases/clean_growth/raw.csv", colClasses = "character", check.names = FALSE)
  raw$id[raw$id == raw$id[1]] <- new_id
  write.csv(raw, "evals/cases/clean_growth/raw.csv", row.names = FALSE)
}
probe("report_numeric_case_id", stage = "report", finding = "F10", "a numeric case id does not cause a false privacy alarm", function() {
  set_id("1"); r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 0, detail = sprintf("exit %d %s", r$code, paste(r$status$details, collapse = " | ")))
})
probe("report_regex_case_id", stage = "report", finding = "F10", "a case id with regex characters does not crash the validator", function() {
  set_id("["); r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 0, detail = sprintf("exit %d %s", r$code, paste(r$status$details, collapse = " | ")))
})
probe("completeness_drift_headline", stage = "report", finding = "F07", "flat incidence with rising onset completeness is not reported as growth", function() {
  r <- run_harness("evals/cases/completeness_drift/spec.yaml", "--eval")
  res <- if (r$code == 0) jsonlite::fromJSON(file.path(r$run_dir, "05_report", "results.json")) else list()
  list(ok = r$code == 0 && identical(res$verdict, "uncertain_observation") && !grepl("increasing", res$headline),
       detail = sprintf("exit %d, verdict %s", r$code, res$verdict %||% "none"))
})

# ---- integrity and approvals (F02, F06) -----------------------------------------------------
probe("raw_changed_during_stage", stage = "harness", finding = "F06", "a stage that modifies the raw snapshot", function() {
  inject(stage_script("clean"), c('Sys.chmod(spec$data$raw_path, "0644"); cat("\\n", file = spec$data$raw_path, append = TRUE)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "clean", "integrity_failure")
})
probe("raw_changed_at_checkpoint", stage = "harness", finding = "F06", "raw snapshot modified just before a checkpoint pause", function() {
  inject(stage_script("protocol"), c('Sys.chmod(spec$data$raw_path, "0644"); cat("\\n", file = spec$data$raw_path, append = TRUE)'))
  r <- run_harness(REAL_SPEC)
  list(ok = r$code == 3 && identical(r$status$status, "integrity_failure"), detail = sprintf("exit %d, status %s", r$code, r$status$status))
})
probe("code_changed_during_run", stage = "harness", finding = "F06", "a validator edited while the run is in progress", function() {
  inject(stage_script("analyse"), 'cat("\\n# edited\\n", file = file.path(Sys.getenv("EPI_ROOT"), "skills/epi-model/scripts/validate.R"), append = TRUE)')
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "model", "integrity_failure")
})
probe("approval_requires_terminal", stage = "harness", finding = "F02", "approve.R refuses without an interactive terminal", function() {
  r <- run_harness(REAL_SPEC)
  a <- run_r("framework/approve.R", c(r$run_dir, "protocol", "--by", "probe"))
  list(ok = r$code == 2 && a$code == 1 && any(grepl("terminal", a$out)) && !file.exists(file.path(r$run_dir, "approvals", "protocol.json")),
       detail = sprintf("run exit %d, approve exit %d", r$code, a$code))
})
probe("dashboard_approval_requires_pin", stage = "harness", finding = "F02", "the dashboard's Approve route refuses without the session PIN and locks after five wrong PINs", function() {
  r <- run_harness(REAL_SPEC)
  f <- tempfile(fileext = ".R")
  writeLines(c('source("framework/lib.R"); source("framework/approval.R"); d <- commandArgs(TRUE)[1]',
               'no_pin <- approve_with_pin(d, "protocol", "probe", "", "1234")$ok',                     # no PIN chosen in a terminal
               'options(epi.approval_pin = list(salt = "s", hash = pin_hash("right-pin", "s")))',
               'wrong <- vapply(1:5, function(i) approve_with_pin(d, "protocol", "probe", "", "guess")$ok, TRUE)',
               'locked <- approve_with_pin(d, "protocol", "probe", "", "right-pin")$ok',                # locked after five wrong
               'cat(sprintf("RESULT %s %s %s %s
", no_pin, any(wrong), locked, file.exists(file.path(d, "approvals", "protocol.json"))))'), f)
  a <- run_r(f, r$run_dir)
  res <- strsplit(sub("^RESULT ", "", grep("^RESULT", a$out, value = TRUE)), " ")[[1]]
  list(ok = r$code == 2 && identical(res, rep("FALSE", 4)),
       detail = sprintf("run exit %d; no PIN / wrong / locked / approval file: %s", r$code, paste(res, collapse = " ")))
})
probe("resume_without_approval", stage = "harness", finding = "F02", "resume stays paused without an approval record", function() {
  r <- run_harness(REAL_SPEC); s <- run_r("run_pipeline.R", c("--resume", r$run_dir))
  list(ok = r$code == 2 && s$code == 2, detail = sprintf("run exit %d, resume exit %d", r$code, s$code))
})
probe("resume_after_output_change", stage = "harness", finding = "F02", "reviewed outputs changed after the checkpoint", function() {
  r <- run_harness(REAL_SPEC)
  p <- file.path(r$run_dir, "00_protocol", "protocol.md"); Sys.chmod(p, "0644"); cat("\n", file = p, append = TRUE)
  s <- run_r("run_pipeline.R", c("--resume", r$run_dir))
  list(ok = r$code == 2 && s$code == 3, detail = sprintf("run exit %d, resume exit %d", r$code, s$code))
})
probe("eval_mode_on_real_spec", stage = "harness", finding = "F02", "--eval cannot skip checkpoints for a real analysis", function() {
  r <- run_harness(REAL_SPEC, "--eval")
  list(ok = r$code == 4, detail = sprintf("exit %d", r$code))
})

# ---- tool policy and standard ------------------------------------------------------------
probe("hook_blocks_known_bypasses", stage = "framework", finding = "F06", "hook blocks the review's bypasses and human-only commands", function() {
  hook <- function(tool, input) { f <- tempfile(); writeLines(jsonlite::toJSON(list(tool_name = tool, tool_input = input), auto_unbox = TRUE), f)
    suppressWarnings(system2("python3", "framework/guardrails/protect_paths.py", stdin = f, stdout = FALSE, stderr = FALSE)) }
  blocked <- c(
    hook("Write", list(file_path = "data/raw/test.csv")),
    hook("NotebookEdit", list(notebook_path = "data/raw/x.ipynb")),
    hook("Bash", list(command = "python3 -c \"open('data/raw/test.csv','a').write('x')\"")),
    hook("Bash", list(command = "rm skills/epi-model/scripts/validate.R; true")),
    hook("Bash", list(command = "cd data/raw && rm test.csv")),
    hook("Bash", list(command = "Rscript framework/approve.R outputs/x clean --by me")),
    hook("Bash", list(command = "Rscript evals/score.R --promote --by me")))
  allowed <- c(hook("Bash", list(command = "Rscript run_pipeline.R specs/example_outbreak.yaml")),
               hook("Edit", list(file_path = "skills/epi-clean/scripts/run.R")),
               hook("Bash", list(command = "head data/raw/example_linelist.csv")))
  list(ok = all(blocked == 2) && all(allowed == 0),
       detail = sprintf("blocked: %s; allowed: %s", paste(blocked, collapse = ","), paste(allowed, collapse = ",")))
})
probe("lint_detects_missing_section", stage = "framework", finding = "C4", "skill lint fails when a required section is removed", function() {
  p <- "skills/epi-model/SKILL.md"; md <- readLines(p)
  writeLines(sub("^## Claims this output supports$", "## Notes", md), p)
  r <- run_r("framework/lint_skills.R")
  list(ok = r$code == 1, detail = sprintf("lint exit %d", r$code))
})

# ---- v0.2: PECO question, Z3 formalisation, FAIR package ---------------------------------------
# Finding ids: Q = formal question, Z = Z3 layer, F = FAIR package, R = requirements trace.
restrict_population <- function() edit_spec(EVAL_SPEC, function(s) { s$question$population$districts <- list("North", "South"); s })

probe("spec_population_unknown_district", stage = "protocol", finding = "Q", "a population district outside the reference list is rejected", function() {
  edit_spec(EVAL_SPEC, function(s) { s$question$population$districts <- list("North", "Atlantis"); s })
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("question.population.districts", r$out)), detail = sprintf("exit %d", r$code))
})
probe("formal_spec_age_bands", stage = "harness", finding = "Z", "Z3 preflight rejects age bands that do not cover [0, age_max]", function() {
  edit_spec(EVAL_SPEC, function(s) { s$reference$age_bands <- list(0, 5, 15, 25, 45, 65, 100); s })   # schema-valid, age_max 120
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("formal preflight", r$out)) && any(grepl("age_bands_cover_range", r$out)),
       detail = sprintf("exit %d", r$code))
})
probe("formal_unknown_fails", stage = "harness", finding = "Z", "a solver answer 'unknown' fails the obligation", function() {
  bin <- tempfile("fakez3-"); dir.create(bin)
  writeLines(c("#!/bin/sh", 'if [ "$1" = "--version" ]; then echo "Z3 version fake"; exit 0; fi',
               'for f; do :; done',
               'grep -o "(echo \\"@obligation [A-Za-z0-9_]*" "$f" | sed "s/(echo \\"//" | while read -r l; do echo "$l"; echo unknown; done'),
             file.path(bin, "z3"))
  Sys.chmod(file.path(bin, "z3"), "0755"); old <- Sys.getenv("PATH"); Sys.setenv(PATH = paste(bin, old, sep = ":"))
  r <- run_harness(EVAL_SPEC, "--eval"); Sys.setenv(PATH = old)
  list(ok = r$code == 4 && any(grepl("got unknown", r$out)), detail = sprintf("exit %d", r$code))
})
probe("formal_vacuity_guard", stage = "harness", finding = "Z", "contradictory facts are caught by facts_consistent, not proved vacuously", function() {
  cat("\n(assert false)\n", file = "framework/formal/theory/peco.smt2", append = TRUE)
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("facts_consistent (expected sat, got unsat)", r$out, fixed = TRUE)), detail = sprintf("exit %d", r$code))
})
probe("formal_stale_result", stage = "harness", finding = "Z", "a formal result with a wrong nonce is rejected", function() {
  src <- readLines("framework/formal/prove.R")
  writeLines(sub('nonce = Sys.getenv("EPI_FORMAL_NONCE")', 'nonce = if (set == "clean") "stale" else Sys.getenv("EPI_FORMAL_NONCE")', src, fixed = TRUE),
             "framework/formal/prove.R")
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 1 && any(grepl("stale", r$status$details)) && !("clean" %in% r$status$completed_stages),
       detail = sprintf("exit %d; %s", r$code, paste(r$status$details, collapse = " | ")))
})
probe("formal_result_changed_at_checkpoint", stage = "harness", finding = "Z", "a formal result edited after the checkpoint invalidates the review", function() {
  r <- run_harness(REAL_SPEC)
  p <- file.path(r$run_dir, "formal", "protocol.json"); Sys.chmod(p, "0644"); cat(" ", file = p, append = TRUE)
  s <- run_r("run_pipeline.R", c("--resume", r$run_dir))
  list(ok = r$code == 2 && s$code == 3, detail = sprintf("run exit %d, resume exit %d", r$code, s$code))
})
probe("protocol_population_mismatch", stage = "protocol", finding = "Q", "question.json widened to all districts while the spec restricts them (validator neutralised)", function() {
  restrict_population(); fake_validator("protocol")
  inject(stage_script("protocol"), c('q <- jsonlite::fromJSON(file.path(out, "question.json"), simplifyVector = FALSE)',
    'q$population$operational$districts_all <- TRUE',
    'jsonlite::write_json(q, file.path(out, "question.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "protocol", "population_matches_spec")
})
probe("protocol_dictionary_missing_column", stage = "protocol", finding = "Q", "a contract column missing from the dictionary (validator neutralised)", function() {
  fake_validator("protocol")
  inject(stage_script("protocol"), c('d <- jsonlite::fromJSON(file.path(out, "data_dictionary.json"), simplifyVector = FALSE)',
    'i <- which(vapply(d$resources, `[[`, "", "path") == "02_analyse/incidence_daily.csv")',
    'd$resources[[i]]$schema$fields <- d$resources[[i]]$schema$fields[-2]',
    'jsonlite::write_json(d, file.path(out, "data_dictionary.json"), auto_unbox = TRUE, pretty = TRUE)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "protocol", "dictionary_matches_contract")
})
probe("formal_clean_domain_violation", stage = "clean", finding = "Z", "a district outside its domain in clean.csv (validator neutralised)", function() {
  fake_validator("clean")
  inject(stage_script("clean"), c('x <- read.csv(file.path(out, "clean.csv"), colClasses = "character")', 'x$district[1] <- "Atlantis"',
                                  'write.csv(x, file.path(out, "clean.csv"), row.names = FALSE)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "clean", "categorical_values_in_domain")
})
probe("analyse_population_ignored", stage = "analyse", finding = "Q", "the analysis ignores the population restriction", function() {
  restrict_population()
  src <- readLines(stage_script("analyse")); writeLines(sub("clean <- clean_all[in_pop, ]", "clean <- clean_all", src, fixed = TRUE), stage_script("analyse"))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "analyse")
})
probe("formal_analyse_population_predicate", stage = "analyse", finding = "Z", "outputs for another population than the PECO one (validator neutralised)", function() {
  restrict_population(); fake_validator("analyse")
  src <- readLines(stage_script("analyse")); writeLines(sub("clean <- clean_all[in_pop, ]", "clean <- clean_all", src, fixed = TRUE), stage_script("analyse"))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "analyse", "population_count_matches_predicate")
})
probe("analyse_population_restricted", stage = "analyse", finding = "Q", "a population restriction is applied end to end and the run completes", function() {
  restrict_population()
  r <- run_harness(EVAL_SPEC, "--eval")
  s <- if (r$code == 0) jsonlite::fromJSON(file.path(r$run_dir, "02_analyse", "summary.json")) else list()
  list(ok = r$code == 0 && isTRUE(s$n_outside_population > 0) && setequal(names(s$by_district), c("North", "South")),
       detail = sprintf("exit %d, %s outside population", r$code, s$n_outside_population %||% "?"))
})
probe("formal_model_window_shifted", stage = "model", finding = "Z", "the reported fit window differs from the specified one (validator neutralised)", function() {
  fake_validator("model")
  inject(stage_script("model"), c('j <- jsonlite::fromJSON(file.path(out, "model_report.json"))',
    'j$fit_window[1] <- format(as.Date(j$fit_window[1]) + 1)',
    'jsonlite::write_json(j, file.path(out, "model_report.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "model", "window_as_specified")
})
probe("formal_visualise_incomplete_week", stage = "visualise", finding = "Z", "a truncated week relabelled complete (validator neutralised)", function() {
  fake_validator("visualise")
  inject(stage_script("visualise"), c('x <- read.csv(file.path(out, "epicurve_data.csv"))',
    'x$status[nrow(x)] <- "complete"', 'write.csv(x, file.path(out, "epicurve_data.csv"), row.names = FALSE)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "visualise", "incomplete_weeks_marked")
})
probe("formal_report_outbreak_claim", stage = "report", finding = "Z", "an outbreak-level claim added to the report (validator neutralised)", function() {
  fake_validator("report")
  inject(stage_script("report"), 'cat("\\nIn short, the outbreak is growing.\\n", file = file.path(out, "report.md"), append = TRUE)')
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "report", "claims_licensed_by_verdict")
})
probe("package_tampered_file", stage = "package", finding = "F", "a crate file changed after its checksum was recorded", function() {
  inject(stage_script("package"), 'cat("\\nedited\\n", file = file.path(crate, "05_report", "report.md"), append = TRUE)')
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "package")
})
probe("formal_package_tampered", stage = "package", finding = "Z", "a tampered crate file (validator neutralised)", function() {
  fake_validator("package")
  inject(stage_script("package"), 'cat("\\nedited\\n", file = file.path(crate, "05_report", "report.md"), append = TRUE)')
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "package", "checksums_match")
})
probe("package_undescribed_file", stage = "package", finding = "F", "an extra file in the crate without a data entity", function() {
  inject(stage_script("package"), 'writeLines("x", file.path(crate, "notes.txt"))')
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "package")
})
probe("package_row_level_leak", stage = "package", finding = "F", "row-level data shipped although the spec says reference_only", function() {
  edit_spec(EVAL_SPEC, function(s) { s$fair$row_level_data <- "reference_only"; s })
  inject(stage_script("package"), 'file.copy(file.path(run_dir, "01_clean", "clean.csv"), file.path(crate, "01_clean", "clean.csv"))')
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "package")
})
probe("package_reference_only_withholds", stage = "package", finding = "F", "reference_only: row-level files withheld, described by checksum, run completes", function() {
  edit_spec(EVAL_SPEC, function(s) { s$fair$row_level_data <- "reference_only"; s })
  r <- run_harness(EVAL_SPEC, "--eval")
  crate <- file.path(r$run_dir, "06_package", "crate")
  m <- if (r$code == 0) jsonlite::fromJSON(file.path(crate, "ro-crate-metadata.json"), simplifyVector = FALSE)[["@graph"]] else list()
  ids <- vapply(m, function(e) e[["@id"]], "")
  list(ok = r$code == 0 && !file.exists(file.path(crate, "input", "raw.csv")) && !file.exists(file.path(crate, "01_clean", "clean.csv")) &&
         all(paste0("#withheld/", c("input/raw.csv", "01_clean/clean.csv", "01_clean/ledger.csv", "01_clean/flags.csv")) %in% ids),
       detail = sprintf("exit %d", r$code))
})
probe("package_verify_script", stage = "package", finding = "F", "formal/verify.sh in the crate reproduces every Z3 result", function() {
  r <- run_harness(EVAL_SPEC, "--eval")
  v <- if (r$code == 0) suppressWarnings(system2("sh", file.path(r$run_dir, "06_package", "crate", "formal", "verify.sh"), stdout = TRUE, stderr = TRUE)) else "run failed"
  list(ok = r$code == 0 && (attr(v, "status") %||% 0L) == 0 && sum(startsWith(v, "OK")) == 8,
       detail = sprintf("exit %d; %s", r$code, paste(v, collapse = " ")))
})
probe("requirements_trace_detects_gap", stage = "framework", finding = "R", "a requirement without existing verification fails the requirements proof", function() {
  rq <- yaml::read_yaml("requirements.yaml")
  rq$requirements[[1]]$verified_by <- c(rq$requirements[[1]]$verified_by, "probe:does_not_exist")
  yaml::write_yaml(rq, "requirements.yaml")
  r <- run_r("framework/check_requirements.R")
  list(ok = r$code == 1 && any(grepl("every_requirement_verified", r$out)), detail = sprintf("exit %d", r$code))
})

# ---- semantic layer: OWL 2 RL + SHACL (v0.3) --------------------------------------------------
# Each probe breaks something that the validator (neutralised) and Z3 do not look at, so that
# the semantic checks have to catch it on their own; the run must stop at the stage's semantic step.
expect_semantic_fail <- function(res, stage, check) {
  d <- paste(res$status$details, collapse = " | ")
  ok <- res$code == 1 && identical(res$status$status, "failed") && !(stage %in% res$status$completed_stages) &&
    grepl("semantic checks", res$status$message %||% "") && grepl(check, d, fixed = TRUE)
  list(ok = ok, detail = sprintf("exit %d, status %s; %s", res$code, res$status$status, substr(paste(res$status$message, d), 1, 200)))
}
edit_crate_metadata <- function(code) inject(stage_script("package"), c(
  'm <- jsonlite::fromJSON(file.path(crate, "ro-crate-metadata.json"), simplifyVector = FALSE)',
  'byid <- function(i) which(vapply(m[["@graph"]], function(e) e[["@id"]], "") == i)', code,
  'jsonlite::write_json(m, file.path(crate, "ro-crate-metadata.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))

probe("semantic_protocol_outcome_unbound", stage = "protocol", finding = "S", "the outcome is bound to no variable in question.json (validator neutralised)", function() {
  fake_validator("protocol")
  inject(stage_script("protocol"), c('q <- jsonlite::fromJSON(file.path(out, "question.json"), simplifyVector = FALSE)',
    'q$variables <- Filter(function(v) !grepl("outcome", v$role), q$variables)',
    'jsonlite::write_json(q, file.path(out, "question.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "protocol", "peco_bound_to_dictionary")
})
probe("semantic_protocol_variable_without_role", stage = "protocol", finding = "S", "a dictionary variable without a role (validator neutralised)", function() {
  fake_validator("protocol")
  inject(stage_script("protocol"), c('d <- jsonlite::fromJSON(file.path(out, "data_dictionary.json"), simplifyVector = FALSE)',
    'i <- which(vapply(d$resources, `[[`, "", "path") == "02_analyse/incidence_daily.csv")',
    'd$resources[[i]]$schema$fields[[2]][["x-peco-role"]] <- ""',
    'jsonlite::write_json(d, file.path(out, "data_dictionary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "protocol", "variable_defined")
})
probe("semantic_package_undefined_column", stage = "package", finding = "S", "a published table measures a column the dictionary does not define (validator neutralised)", function() {
  fake_validator("package")
  edit_crate_metadata(c('i <- byid("02_analyse/incidence_daily.csv")',
    'm[["@graph"]][[i]]$variableMeasured <- c(m[["@graph"]][[i]]$variableMeasured, list(list(`@id` = "#var/02_analyse/incidence_daily.csv/undefined")))'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "package", "table_columns_defined")
})
probe("semantic_package_lineage_broken", stage = "package", finding = "S", "the provenance no longer links the results to the spec (validator neutralised)", function() {
  fake_validator("package")
  edit_crate_metadata(c('i <- byid("#action/protocol")', 'm[["@graph"]][[i]]$object <- list(`@id` = "README.md")'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "package", "lineage_reaches_inputs")
})
probe("semantic_package_validation_missing", stage = "package", finding = "S", "the provenance drops a stage's validation (validator neutralised)", function() {
  fake_validator("package")
  edit_crate_metadata(c('m[["@graph"]] <- m[["@graph"]][-byid("#action/model/validate")]',
    'r <- byid("./"); m[["@graph"]][[r]]$mentions <- Filter(function(x) x[["@id"]] != "#action/model/validate", m[["@graph"]][[r]]$mentions)'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "package", "stage_outputs_verified")
})
probe("semantic_package_action_two_kinds", stage = "package", finding = "S", "an action classified as both a stage run and a Z3 verification: OWL disjointness (validator neutralised)", function() {
  fake_validator("package")
  edit_crate_metadata(c('i <- byid("#action/model/formal")',
    'm[["@graph"]][[i]]$instrument <- list(list(`@id` = "#z3"), list(`@id` = "#skill/epi-model"))'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval"), "package", "graph_consistent")
})
probe("semantic_vacuous_shape_fails", stage = "package", finding = "S", "a shape with no focus nodes fails instead of holding vacuously", function() {
  r <- run_harness(EVAL_SPEC, "--eval")
  if (r$code != 0) return(list(ok = FALSE, detail = sprintf("run exit %d", r$code)))
  meta <- file.path(r$run_dir, "06_package", "crate", "ro-crate-metadata.json"); Sys.chmod(meta, "0644")
  m <- jsonlite::fromJSON(meta, simplifyVector = FALSE)
  m[["@graph"]] <- Filter(function(e) !identical(e[["@type"]], "CreateAction"), m[["@graph"]])
  jsonlite::write_json(m, meta, auto_unbox = TRUE, pretty = TRUE, digits = NA)
  out <- tempfile("sem-"); s <- suppressWarnings(system2("python3", c("framework/semantic/check.py", "package",
    file.path(r$run_dir, "input", "spec.yaml"), r$run_dir, paste0("--out=", out)), stdout = TRUE, stderr = TRUE))
  res <- jsonlite::fromJSON(file.path(out, "package.json"), simplifyVector = FALSE)
  chk <- Filter(function(c) c$id == "stage_outputs_verified", res$checks)[[1]]
  list(ok = (attr(s, "status") %||% 0L) == 1 && !isTRUE(res$passed) && chk$focus_nodes == 0 && !isTRUE(chk$passed),
       detail = sprintf("stage_outputs_verified: %d focus nodes, passed %s", chk$focus_nodes, chk$passed))
})
probe("semantic_result_changed_at_checkpoint", stage = "harness", finding = "S", "a semantic result edited after the checkpoint invalidates the review", function() {
  r <- run_harness(REAL_SPEC)
  p <- file.path(r$run_dir, "semantic", "protocol.json"); Sys.chmod(p, "0644"); cat(" ", file = p, append = TRUE)
  s <- run_r("run_pipeline.R", c("--resume", r$run_dir))
  list(ok = r$code == 2 && s$code == 3, detail = sprintf("run exit %d, resume exit %d", r$code, s$code))
})
probe("semantic_verify_script", stage = "package", finding = "S", "semantic/verify.sh in the crate reproduces every semantic result", function() {
  r <- run_harness(EVAL_SPEC, "--eval")
  v <- if (r$code == 0) suppressWarnings(system2("sh", file.path(r$run_dir, "06_package", "crate", "semantic", "verify.sh"), stdout = TRUE, stderr = TRUE)) else "run failed"
  list(ok = r$code == 0 && (attr(v, "status") %||% 0L) == 0 && any(v == "OK    protocol"),
       detail = sprintf("exit %d; %s", r$code, paste(v, collapse = " ")))
})
probe("formal_package_semantic_result_failed", stage = "package", finding = "S", "Z3 rejects a crate whose shipped semantic result did not pass (validator neutralised)", function() {
  fake_validator("package")
  inject(stage_script("package"), c('p <- file.path(crate, "semantic", "protocol.json"); j <- jsonlite::fromJSON(p, simplifyVector = FALSE)',
    'j$passed <- FALSE; jsonlite::write_json(j, p, auto_unbox = TRUE, pretty = TRUE)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "package", "upstream_semantic_passed")
})

# ---- architecture and component switches (v0.4) -------------------------------------------------------
probe("disable_refused_for_real_analysis", stage = "harness", finding = "E", "a real analysis cannot switch a guard off", function() {
  r <- run_r("run_pipeline.R", c(REAL_SPEC, "--disable=z3"))
  list(ok = r$code == 4 && any(grepl("only allowed for evaluation runs", r$out)), detail = sprintf("exit %d", r$code))
})
probe("disabled_guard_declared", stage = "package", finding = "E", "an evaluation run with Z3 and validators off completes and declares exactly that", function() {
  r <- run_harness(EVAL_SPEC, "--eval", "--disable=z3,validator")
  crate <- file.path(r$run_dir, "06_package", "crate")
  ok <- r$code == 0 && !dir.exists(file.path(crate, "formal")) &&
    any(grepl("Not run: Z3 was disabled", readLines(file.path(crate, "05_report", "report.md")))) && {
      g <- jsonlite::fromJSON(file.path(crate, "ro-crate-metadata.json"), simplifyVector = FALSE)[["@graph"]]
      v <- setNames(vapply(g, function(e) as.character(e$value %||% ""), ""), vapply(g, `[[`, "", "@id"))
      identical(unname(v[c("#component/z3", "#component/validator", "#component/semantic")]), c("disabled", "disabled", "enabled")) &&
        !any(grepl("/(validate|formal)$", names(v))) }
  list(ok = ok, detail = sprintf("exit %d", r$code))
})
probe("semantic_configuration_misdeclared", stage = "package", finding = "E", "a crate that claims a disabled validator ran is rejected by SHACL", function() {
  edit_crate_metadata(c('m[["@graph"]][[byid("#component/validator")]]$value <- "enabled"'))
  expect_semantic_fail(run_harness(EVAL_SPEC, "--eval", "--disable=validator"), "package", "configuration_declared")
})
probe("architecture_detects_mismatch", stage = "framework", finding = "E", "the Z3 architecture proof fails when the model's toggles differ from the harness", function() {
  a <- readLines("architecture.yaml"); writeLines(sub("^    toggle: integrity$", "    toggle: integrity_renamed", a), "architecture.yaml")
  r <- run_r("framework/check_architecture.R")
  list(ok = r$code == 1 && any(grepl("toggles_match_harness .*FAILED", r$out)), detail = sprintf("exit %d", r$code))
})

# ---- interface: live run dashboard (v0.5) ---------------------------------------------------------------
dashboard_data_of <- function(path) {
  h <- paste(readLines(path, warn = FALSE), collapse = "\n")
  m <- regmatches(h, regexpr('(?s)<script type="application/json" id="data">.*?</script>', h, perl = TRUE))
  jsonlite::fromJSON(sub("</script>$", "", sub('^<script type="application/json" id="data">', "", m)), simplifyVector = FALSE)
}
probe("dashboard_rendered", stage = "harness", finding = "V", "a completed run has a dashboard showing every stage and gate passed, and an index of runs", function() {
  r <- run_harness(EVAL_SPEC, "--eval")
  d <- dashboard_data_of(file.path(r$run_dir, "dashboard.html"))
  gates_ok <- all(vapply(d$stages, function(s) all(vapply(s$gates, function(g) g$state %in% c("passed", "na"), TRUE)), TRUE))
  ok <- r$code == 0 && identical(d$run$status, "completed") && isTRUE(d$run$finished) && length(d$stages) == 7 && gates_ok &&
    !any(grepl("http-equiv=\"refresh\"", readLines(file.path(r$run_dir, "dashboard.html")))) && file.exists(file.path(dirname(r$run_dir), "index.html"))
  list(ok = ok, detail = sprintf("exit %d, status %s, %d stages", r$code, d$run$status, length(d$stages)))
})
probe("dashboard_shows_failure", stage = "harness", finding = "V", "a run stopped by a validator shows the failed gate, the reason and later stages not reached", function() {
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "incidence_daily.csv")); x$cases <- rev(x$cases)',
                                     'write.csv(x, file.path(out, "incidence_daily.csv"), row.names = FALSE)'))
  r <- run_harness(EVAL_SPEC, "--eval")
  d <- dashboard_data_of(file.path(r$run_dir, "dashboard.html"))
  st <- setNames(d$stages, vapply(d$stages, `[[`, "", "name"))
  ok <- r$code == 1 && identical(d$run$status, "failed") && identical(st$analyse$gates$validator$state, "failed") &&
    length(st$analyse$gates$validator$problems) > 0 && identical(st$model$gates$run$state, "not_reached") && grepl("validation of 'analyse'", d$run$message)
  list(ok = ok, detail = sprintf("exit %d; analyse validator %s; model %s", r$code, st$analyse$gates$validator$state, st$model$gates$run$state))
})
probe("hook_records_activity", stage = "framework", finding = "V", "the hook records allowed and blocked agent calls (target only) for the dashboard", function() {
  hook <- function(json) { f <- tempfile(); writeLines(json, f); system2("python3", "framework/guardrails/protect_paths.py", stdin = f, stdout = FALSE, stderr = FALSE) }
  a <- hook('{"tool_name":"Read","tool_input":{"file_path":"skills/epi-model/SKILL.md"}}')
  b <- hook('{"tool_name":"Write","tool_input":{"file_path":"framework/lib.R","content":"SECRET-CONTENT"}}')
  log <- readLines("outputs/agent_activity.jsonl")
  e <- lapply(log, jsonlite::fromJSON)
  list(ok = a == 0 && b == 2 && length(e) == 2 && identical(e[[1]]$decision, "allowed") && identical(e[[2]]$decision, "blocked") &&
         identical(e[[2]]$target, "framework/lib.R") && !any(grepl("SECRET-CONTENT", log, fixed = TRUE)),
       detail = sprintf("exits %d/%d, %d entries", a, b, length(e)))
})
probe("dashboard_never_breaks_run", stage = "harness", finding = "V", "a dashboard that cannot render does not stop or change the run", function() {
  unlink("framework/dashboard_template.html")
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 0 && !file.exists(file.path(r$run_dir, "dashboard.html")), detail = sprintf("exit %d", r$code))
})

# ---- hypotheses and the knowledge ledger (v0.8) ----------------------------------------------
H1 <- list(id = "H1", version = 1L, statement = "Recorded cases with a known onset date double at least every 14 days.",
           rationale = "Doubling times of 7 to 10 days in comparable outbreaks.", parameter = "growth_rate",
           region = list(at_least = 0.0495))
LEDGER <- "runs/eval-ledger.jsonl"
with_hypothesis <- function(h, spec = EVAL_SPEC) edit_spec(spec, function(s) { s$hypothesis <- h; s })
revise <- function(h, ...) { ch <- list(...); out <- modifyList(h, ch[names(ch) != "region"]); if (!is.null(ch$region)) out$region <- ch$region; out }
DECLINING <- "evals/cases/declining/spec.yaml"
run_id_of <- function(r) basename(r$run_dir %||% "")
two_runs <- function() {        # H1@1 supported on clean growth, then contradicted on a declining outbreak
  with_hypothesis(H1); a <- run_harness(EVAL_SPEC, "--eval", "--out=runs", paste0("--ledger=", LEDGER))
  with_hypothesis(H1, DECLINING); b <- run_harness(DECLINING, "--eval", "--out=runs", paste0("--ledger=", LEDGER))
  list(a = a, b = b)
}
expect_learning_fail <- function(r, obligation) {
  ok <- r$code == 4 && any(grepl("INVALID HYPOTHESIS", r$out)) && any(grepl(obligation, r$out, fixed = TRUE))
  list(ok = ok, detail = sprintf("exit %d; %s", r$code, paste(grep("obligations not discharged|INVALID", r$out, value = TRUE), collapse = " | ")))
}

probe("hypothesis_assessed_and_recorded", stage = "report", finding = "H", "a hypothesis is assessed in the report and its outcome recorded in the ledger", function() {
  with_hypothesis(H1)
  r <- run_harness(EVAL_SPEC, "--eval", "--out=runs", paste0("--ledger=", LEDGER))
  res <- if (!is.na(r$run_dir)) jsonlite::fromJSON(file.path(r$run_dir, "05_report", "results.json")) else list()
  L <- if (file.exists(LEDGER)) readLines(LEDGER) else character()
  ok <- r$code == 0 && identical(res$hypothesis$outcome, "supported") && length(L) == 1 && grepl('"outcome":"supported"', L[1], fixed = TRUE)
  list(ok = ok, detail = sprintf("exit %d, outcome %s, ledger entries %d", r$code, res$hypothesis$outcome %||% "-", length(L)))
})

probe("hypothesis_outcome_misreported", stage = "report", finding = "H", "a report that misstates the hypothesis outcome is rejected by the validator", function() {
  with_hypothesis(H1)
  inject(stage_script("report"), c('x <- jsonlite::fromJSON(file.path(run_dir, "05_report", "results.json"), simplifyVector = FALSE)',
    'x$hypothesis$outcome <- "contradicted"', 'jsonlite::write_json(x, file.path(run_dir, "05_report", "results.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))
  expect_fail_at(run_harness(EVAL_SPEC, "--eval"), "report")
})

probe("formal_hypothesis_outcome_misreported", stage = "report", finding = "H", "Z3 rejects a misstated hypothesis outcome (validator neutralised)", function() {
  with_hypothesis(H1); fake_validator("report")
  inject(stage_script("report"), c('x <- jsonlite::fromJSON(file.path(run_dir, "05_report", "results.json"), simplifyVector = FALSE)',
    'x$hypothesis$outcome <- "inconclusive"', 'jsonlite::write_json(x, file.path(run_dir, "05_report", "results.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "report", "hypothesis_outcome_entailed")
})

probe("hypothesis_unfalsifiable", stage = "spec", finding = "H", "a hypothesis that no plausible value of r could contradict is refused before the run", function() {
  with_hypothesis(revise(H1, region = list(at_least = -1)))
  expect_learning_fail(run_harness(EVAL_SPEC, "--eval"), "revision_stays_falsifiable")
})

probe("revision_ignores_evidence", stage = "spec", finding = "H", "a revision that leaves out a contradicting run is refused", function() {
  rr <- two_runs()
  with_hypothesis(revise(H1, version = 2L, region = list(at_least = 0.02), revises = "H1@1", accounts_for = list(run_id_of(rr$a))), DECLINING)
  expect_learning_fail(run_harness(DECLINING, "--eval", paste0("--ledger=", LEDGER)), "revision_cites_all_evidence")
})

probe("revision_still_contradicted", stage = "spec", finding = "H", "a revision that a cited run contradicts is refused", function() {
  rr <- two_runs()
  with_hypothesis(revise(H1, version = 2L, region = list(at_least = 0), revises = "H1@1",
                                      accounts_for = list(run_id_of(rr$a), run_id_of(rr$b))), DECLINING)
  expect_learning_fail(run_harness(DECLINING, "--eval", paste0("--ledger=", LEDGER)), "revision_accounts_for_evidence")
})

probe("revision_admitted", stage = "spec", finding = "H", "a revision compatible with every earlier run is admitted and recorded as the next version", function() {
  rr <- two_runs()
  with_hypothesis(revise(H1, version = 2L, statement = "Recorded cases change by less than 10% a day in either direction.",
                                      region = list(between = c(-0.1, 0.1)), revises = "H1@1",
                                      accounts_for = list(run_id_of(rr$a), run_id_of(rr$b))), DECLINING)
  r <- run_harness(DECLINING, "--eval", "--out=runs", paste0("--ledger=", LEDGER))
  st <- run_r("framework/learn.R", c("status", paste0("--ledger=", LEDGER)))
  ok <- rr$b$code == 0 && r$code == 0 && length(readLines(LEDGER)) == 3 && st$code == 0 &&
    any(grepl("current: version 2", readLines(file.path(dirname(LEDGER), "THEORY.md"))))
  list(ok = ok, detail = sprintf("exits %d/%d/%d; status exit %d", rr$a$code, rr$b$code, r$code, st$code))
})

probe("revision_unchanged_claim", stage = "spec", finding = "H", "a new version that restates the old region is refused", function() {
  rr <- two_runs()
  with_hypothesis(revise(H1, version = 2L, revises = "H1@1", accounts_for = list(run_id_of(rr$a), run_id_of(rr$b))), DECLINING)
  r <- run_harness(DECLINING, "--eval", paste0("--ledger=", LEDGER))
  expect_learning_fail(r, "revision_changes_claim")
})

probe("ledger_tampered", stage = "spec", finding = "H", "an edited ledger entry breaks the hash chain and blocks the next run", function() {
  with_hypothesis(H1); run_harness(EVAL_SPEC, "--eval", "--out=runs", paste0("--ledger=", LEDGER))
  L <- readLines(LEDGER); writeLines(sub('"outcome":"supported"', '"outcome":"contradicted"', L, fixed = TRUE), LEDGER)
  expect_learning_fail(run_harness(EVAL_SPEC, "--eval", paste0("--ledger=", LEDGER)), "ledger_chain_intact")
})

probe("eval_default_ledger_refused", stage = "harness", finding = "H", "an evaluation run cannot write to the knowledge ledger of real analyses", function() {
  with_hypothesis(H1)
  r <- run_harness(EVAL_SPEC, "--eval", "--ledger=knowledge/ledger.jsonl")
  list(ok = r$code == 4 && !file.exists("knowledge/ledger.jsonl"), detail = sprintf("exit %d", r$code))
})

probe("formal_hypothesis_not_about_estimand", stage = "protocol", finding = "H", "Z3 rejects a hypothesis that is not about the question's effect measure (validator neutralised)", function() {
  with_hypothesis(H1); fake_validator("protocol")
  inject(stage_script("protocol"), c('x <- jsonlite::fromJSON(file.path(run_dir, "00_protocol", "question.json"), simplifyVector = FALSE)',
    'x$hypothesis$estimand <- "case_fatality_ratio"', 'jsonlite::write_json(x, file.path(run_dir, "00_protocol", "question.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")'))
  expect_formal_fail(run_harness(EVAL_SPEC, "--eval"), "protocol", "hypothesis_well_formed")
})

# ---- outcome handling: missing onset dates, reporting delay, report date (v0.9) --------------------------------
MESSY_SPEC <- "evals/cases/missing_onset_nowcast/spec.yaml"
probe("spec_report_basis_with_impute", stage = "spec", finding = "M", "counting by report date while imputing onsets is refused before the run", function() {
  edit_spec(EVAL_SPEC, function(s) { s$question$outcome$date_basis <- "report"; s$question$outcome$missing_onset <- "impute"; s })
  r <- run_harness(EVAL_SPEC, "--eval")
  list(ok = r$code == 4 && any(grepl("counting by report date", r$out)), detail = sprintf("exit %d", r$code))
})
probe("protocol_outcome_handling_mismatch", stage = "protocol", finding = "M", "question.json leaves out missing onsets while the spec imputes them (validator neutralised)", function() {
  fake_validator("protocol")
  inject(stage_script("protocol"), c('q <- jsonlite::fromJSON(file.path(out, "question.json"), simplifyVector = FALSE)',
    'q$outcome$operational$missing_onset <- "exclude"',
    'jsonlite::write_json(q, file.path(out, "question.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")'))
  expect_formal_fail(run_harness(MESSY_SPEC, "--eval"), "protocol", "outcome_handling_matches_spec")
})
probe("analyse_report_onset_dropped", stage = "analyse", finding = "M", "cases without onset date dropped from report_onset_counts.csv", function() {
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "report_onset_counts.csv"), colClasses = "character")',
    'x$cases <- as.integer(x$cases); write.csv(x[x$date_onset != "", ], file.path(out, "report_onset_counts.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(MESSY_SPEC, "--eval"), "analyse")
})
probe("formal_analyse_report_onset_dropped", stage = "analyse", finding = "M", "cases without onset date dropped from report_onset_counts.csv (validator neutralised)", function() {
  fake_validator("analyse")
  inject(stage_script("analyse"), c('x <- read.csv(file.path(out, "report_onset_counts.csv"), colClasses = "character")',
    'x$cases <- as.integer(x$cases); write.csv(x[x$date_onset != "", ], file.path(out, "report_onset_counts.csv"), row.names = FALSE)'))
  expect_formal_fail(run_harness(MESSY_SPEC, "--eval"), "analyse", "report_onset_matches_predicate")
})
drop_imputed <- c('x <- read.csv(file.path(out, "imputations.csv"))',
  'k <- x$imputation == 2; x$cases[k] <- x$cases[k] - x$imputed[k]; x$imputed[k] <- 0L',
  'write.csv(x, file.path(out, "imputations.csv"), row.names = FALSE)')
probe("model_imputation_drops_cases", stage = "model", finding = "M", "one imputed series silently loses its imputed cases", function() {
  inject(stage_script("model"), drop_imputed)
  expect_fail_at(run_harness(MESSY_SPEC, "--eval"), "model")
})
probe("formal_model_imputation_not_conserved", stage = "model", finding = "M", "one imputed series silently loses its imputed cases (validator neutralised)", function() {
  fake_validator("model"); inject(stage_script("model"), drop_imputed)
  expect_formal_fail(run_harness(MESSY_SPEC, "--eval"), "model", "imputation_conserves_cases")
})
probe("model_nowcast_fabricated", stage = "model", finding = "M", "the expected fractions of the last ten days halved, inflating recent cases", function() {
  inject(stage_script("model"), c('x <- read.csv(file.path(out, "imputations.csv"))',
    'k <- as.Date(x$date) > cutoff - 10; x$expected_fraction[k] <- x$expected_fraction[k] / 2',
    'write.csv(x, file.path(out, "imputations.csv"), row.names = FALSE)'))
  expect_fail_at(run_harness(MESSY_SPEC, "--eval"), "model")
})
probe("formal_model_drift_rule_ignored", stage = "model", finding = "M", "a drift flag that does not follow the protocol's rule (validator neutralised)", function() {
  fake_validator("model")
  inject(stage_script("model"), c('j <- jsonlite::fromJSON(file.path(out, "model_report.json"), simplifyVector = FALSE)',
    'j$observation_drift <- !isTRUE(j$observation_drift)',
    'jsonlite::write_json(j, file.path(out, "model_report.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")'))
  expect_formal_fail(run_harness(MESSY_SPEC, "--eval"), "model", "observation_drift_by_rule")
})
probe("imputation_corrects_completeness_drift", stage = "report", finding = "M", "flat incidence with rising onset completeness, onsets imputed: no artefactual trend, no drift verdict", function() {
  r <- run_harness("evals/cases/completeness_drift_imputed/spec.yaml", "--eval")
  res <- if (r$code == 0) jsonlite::fromJSON(file.path(r$run_dir, "05_report", "results.json")) else list()
  list(ok = r$code == 0 && identical(res$verdict, "uncertain") && grepl("missing onset dates imputed", res$headline, fixed = TRUE),
       detail = sprintf("exit %d, verdict %s", r$code, res$verdict %||% "none"))
})
probe("report_date_basis_runs", stage = "report", finding = "M", "a linelist without any onset date is analysed by report date end to end", function() {
  r <- run_harness("evals/cases/report_date_only/spec.yaml", "--eval")
  res <- if (r$code == 0) jsonlite::fromJSON(file.path(r$run_dir, "05_report", "results.json")) else list()
  list(ok = r$code == 0 && grepl("by report date", res$headline, fixed = TRUE) && isTRUE(res$cases$n_with_onset == 0),
       detail = sprintf("exit %d, headline: %s", r$code, substr(res$headline %||% "", 1, 60)))
})
