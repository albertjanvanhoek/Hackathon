#!/usr/bin/env Rscript
# Harness: spec -> clean -> analyse -> model -> visualise -> report.
#
#   Rscript run_pipeline.R <spec.yaml> [--out=outputs]   start a new run
#   Rscript run_pipeline.R <spec.yaml> --eval [--out=…]  evaluation run (specs under evals/ or tests/ only)
#   Rscript run_pipeline.R --resume <run_dir>            continue a paused run after human approval
#
# Exit codes: 0 completed · 1 failed · 2 paused for approval · 3 integrity failure · 4 invalid spec/usage
#
# The harness, not the stages, decides whether a run is valid:
#   - preflight: the spec is checked against contracts.yaml before anything runs
#   - inputs are snapshotted into <run_dir>/input/ (read-only) and hashed in manifest.json
#   - after each stage: structural contract check, then the validator; a stage only passes
#     with exit code 0 AND a fresh, well-formed validation.json whose required checks all pass
#   - integrity (inputs, code, earlier outputs) is verified after every stage and before every exit
#   - checkpoints pause the run; continuing requires an approval record whose hashes match
#     what was reviewed (written by framework/approve.R, a human-only command)

source("framework/lib.R")
args <- commandArgs(trailingOnly = TRUE)
contracts <- load_contracts()
STAGES <- stage_names(contracts)
EXIT <- c(completed = 0, failed = 1, paused = 2, integrity_failure = 3, invalid = 4)

die_usage <- function(msg) { cat("ERROR:", msg, "\n"); quit(save = "no", status = EXIT[["invalid"]]) }
rand_hex <- function(n = 8) paste(sample(c(0:9, letters[1:6]), n, TRUE), collapse = "")

# ---------------------------------------------------------------------------
# set up a new run or resume an existing one
# ---------------------------------------------------------------------------
if (length(args) && args[1] == "--resume") {
  if (length(args) < 2 || !dir.exists(args[2])) die_usage("usage: --resume <run_dir>")
  run_dir  <- args[2]
  manifest <- fromJSON(file.path(run_dir, "manifest.json"), simplifyVector = FALSE)
  resuming <- TRUE
} else {
  if (!length(args) || startsWith(args[1], "--")) die_usage("usage: Rscript run_pipeline.R <spec.yaml> [--eval] [--out=dir]")
  spec_path <- args[1]
  eval_mode <- "--eval" %in% args
  out_root  <- sub("^--out=", "", c(grep("^--out=", args, value = TRUE), "--out=outputs")[1])
  if (!file.exists(spec_path)) die_usage(paste("spec not found:", spec_path))
  spec <- read_yaml(spec_path)

  errs <- check_spec(spec, contracts)
  if (length(errs)) { cat("INVALID SPEC\n", paste(" -", errs, collapse = "\n"), "\n"); quit(save = "no", status = EXIT[["invalid"]]) }
  if (eval_mode && !grepl("/(evals/cases|tests)/", normalizePath(spec_path)))
    die_usage("--eval is only allowed for specs under evals/cases/ or tests/; real analyses go through checkpoints")
  if (!file.exists(spec$data$raw_path)) die_usage(paste("raw data not found:", spec$data$raw_path))

  run_id  <- paste0(if (eval_mode) "eval-" else "", spec$analysis$id, "_", format(Sys.time(), "%Y%m%d-%H%M%S"), "_", rand_hex(4))
  dir.create(out_root, recursive = TRUE, showWarnings = FALSE)
  run_dir <- file.path(out_root, run_id)
  if (file.exists(run_dir) || !dir.create(run_dir)) die_usage(paste("run folder exists or cannot be created:", run_dir))
  for (d in c("input", "stages", "checkpoints", "approvals")) dir.create(file.path(run_dir, d))

  raw_snap <- file.path(run_dir, "input", "raw.csv")
  if (!file.copy(spec$data$raw_path, raw_snap)) die_usage("could not snapshot raw data")
  snap_spec <- spec; snap_spec$data$raw_path <- raw_snap
  write_yaml(snap_spec, file.path(run_dir, "input", "spec.yaml"))
  Sys.chmod(file.path(run_dir, "input", c("raw.csv", "spec.yaml")), "0444")

  ch <- code_hashes()
  manifest <- list(
    run_id = run_id, mode = if (eval_mode) "evaluation" else "analysis",
    created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    spec_source = spec_path, spec_md5 = md5(file.path(run_dir, "input", "spec.yaml")),
    raw_source = spec$data$raw_path, raw_source_md5 = md5(spec$data$raw_path),
    raw_md5 = md5(raw_snap), raw_bytes = file.size(raw_snap),
    raw_lines = length(readLines(raw_snap, warn = FALSE)),
    code_digest = code_digest(ch), code_files = ch, git = git_identity(),
    contracts_version = contracts$version, r_version = R.version.string, packages = package_versions())
  write_json(manifest, file.path(run_dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
  resuming <- FALSE
}

spec_snap <- file.path(run_dir, "input", "spec.yaml")
spec <- read_yaml(spec_snap)
eval_mode <- identical(manifest$mode, "evaluation")

log_event <- function(...) cat(toJSON(list(time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), ...), auto_unbox = TRUE),
                               "\n", file = file.path(run_dir, "log.jsonl"), append = TRUE, sep = "")

completed_stages <- function() STAGES[file.exists(file.path(run_dir, "stages", paste0(STAGES, ".json")))]

integrity_errors <- function() {
  e <- character()
  if (md5(file.path(run_dir, "input", "raw.csv")) != manifest$raw_md5) e <- c(e, "input/raw.csv changed")
  if (md5(spec_snap) != manifest$spec_md5) e <- c(e, "input/spec.yaml changed")
  if (code_digest() != manifest$code_digest) e <- c(e, "pipeline code changed during the run")
  for (s in completed_stages()) {
    rec <- fromJSON(file.path(run_dir, "stages", paste0(s, ".json")), simplifyVector = FALSE)
    if (!same_json(outputs_digest(run_dir, stage_of(contracts, s)), rec$outputs))
      e <- c(e, sprintf("outputs of '%s' changed after validation", s))
  }
  e
}

finish <- function(status, message = "", details = character()) {
  if (status != "integrity_failure") {
    ie <- integrity_errors()
    if (length(ie)) { status <- "integrity_failure"; message <- "integrity check failed"; details <- c(details, ie) }
  }
  log_event(event = "run_end", status = status, message = message, details = details)
  write_json(list(run_id = manifest$run_id, status = status, message = message, details = details,
                  completed_stages = completed_stages(), run_dir = normalizePath(run_dir)),
             file.path(run_dir, "run_status.json"), auto_unbox = TRUE, pretty = TRUE)
  cat(sprintf("\n[%s] %s %s\n", toupper(status), manifest$run_id, message))
  if (length(details)) cat(paste(" -", details), sep = "\n")
  cat("Run folder:", run_dir, "\n")
  quit(save = "no", status = EXIT[[status]])
}

# ---------------------------------------------------------------------------
# resume: inputs, code and earlier outputs must be exactly what was reviewed
# ---------------------------------------------------------------------------
if (resuming) {
  ie <- integrity_errors()
  if (length(ie)) finish("integrity_failure", "cannot resume", ie)
  done <- completed_stages()
  last <- tail(done, 1)
  log_event(event = "resume", completed = done)
  if (length(last) && last %in% unlist(spec$checkpoints) && !eval_mode) {
    ap_path <- file.path(run_dir, "approvals", paste0(last, ".json"))
    if (!file.exists(ap_path)) finish("paused", sprintf("stage '%s' is not approved yet (human runs framework/approve.R)", last))
    ap <- fromJSON(ap_path, simplifyVector = FALSE)
    cp <- fromJSON(file.path(run_dir, "checkpoints", paste0(last, ".json")), simplifyVector = FALSE)
    now <- list(raw_md5 = manifest$raw_md5, spec_md5 = manifest$spec_md5, code_digest = code_digest(),
                outputs = outputs_digest(run_dir, stage_of(contracts, last)))
    if (!same_json(ap$hashes, now) || !same_json(cp$hashes, now))
      finish("failed", sprintf("approval for '%s' does not match the current artifacts; review again", last))
    log_event(event = "approval_verified", stage = last, approver = ap$approver)
  }
  todo <- setdiff(STAGES, done)
} else {
  log_event(event = "run_start", run_id = manifest$run_id, mode = manifest$mode)
  todo <- STAGES
}

# ---------------------------------------------------------------------------
# stage loop
# ---------------------------------------------------------------------------
call_script <- function(stage, kind, nonce = "") {
  script <- file.path(stage$skill, "scripts", paste0(kind, ".R"))
  out_log <- file.path(run_dir, paste0(stage$dir, "_", kind, ".log"))
  t0 <- Sys.time()
  code <- system2("Rscript", c(script, shQuote(spec_snap), shQuote(run_dir)),
                  stdout = out_log, stderr = out_log,
                  env = c(paste0("EPI_ROOT=", normalizePath(".")), paste0("EPI_VALIDATION_NONCE=", nonce)))
  list(code = code, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2), log = out_log)
}

for (name in todo) {
  stage <- stage_of(contracts, name)
  cat(sprintf("-> %-10s", name))
  dir.create(file.path(run_dir, stage$dir), showWarnings = FALSE)
  res <- call_script(stage, "run")
  log_event(event = "stage_run", stage = name, exit_code = res$code, seconds = res$secs)
  ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during stage '%s'", name), ie) }
  if (res$code != 0) {
    cat("FAILED\n"); cat(tail(readLines(res$log), 15), sep = "\n")
    finish("failed", sprintf("stage '%s' crashed (see %s)", name, res$log))
  }
  se <- check_outputs(run_dir, stage)
  if (length(se)) { cat("CONTRACT\n"); finish("failed", sprintf("stage '%s' violates its contract", name), se) }

  unlink(file.path(run_dir, stage$dir, "validation.json"))
  nonce <- rand_hex(16)
  val <- call_script(stage, "validate", nonce)
  ve <- check_validation(run_dir, stage, nonce, val$code)
  log_event(event = "stage_validate", stage = name, exit_code = val$code, problems = ve)
  ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during validation of '%s'", name), ie) }
  if (length(ve)) { cat("INVALID\n"); finish("failed", sprintf("validation of '%s' failed", name), ve) }

  outs <- outputs_digest(run_dir, stage)
  write_json(list(stage = name, validated = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), outputs = outs),
             file.path(run_dir, "stages", paste0(name, ".json")), auto_unbox = TRUE, pretty = TRUE)
  Sys.chmod(list.files(file.path(run_dir, stage$dir), full.names = TRUE), "0444")
  cat("ok\n")

  if (name %in% unlist(spec$checkpoints) && !eval_mode) {
    hashes <- list(raw_md5 = manifest$raw_md5, spec_md5 = manifest$spec_md5, code_digest = code_digest(), outputs = outs)
    write_json(list(stage = name, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), hashes = hashes),
               file.path(run_dir, "checkpoints", paste0(name, ".json")), auto_unbox = TRUE, pretty = TRUE)
    review <- switch(name,
      clean = c("- `01_clean/cleaning_report.json`: are the counts plausible?",
                "- `01_clean/flags.csv`: anomalies that need a decision",
                "- `01_clean/ledger.csv`: every transformation, for spot checks"),
      model = c("- `03_model/estimates.csv` and `03_model/model_report.json`: fit window, warnings,",
                "  and the onset-completeness diagnostic (`completeness_trend`)"),
      sprintf("- `%s/`", stage$dir))
    writeLines(c(sprintf("# Checkpoint after stage: %s", name), "",
      "The run is paused. A **human** reviews the outputs below and approves in a terminal:", "", review, "",
      "Approve (human only, needs an interactive terminal):", "",
      sprintf("    Rscript framework/approve.R %s %s --by \"Your Name\"", run_dir, name), "",
      "Then continue the same run (the approval is bound to the exact files reviewed):", "",
      sprintf("    Rscript run_pipeline.R --resume %s", run_dir)), file.path(run_dir, "CHECKPOINT.md"))
    log_event(event = "checkpoint", stage = name)
    finish("paused", sprintf("waiting for human approval of '%s' (see %s/CHECKPOINT.md)", name, run_dir))
  }
}
finish("completed")
