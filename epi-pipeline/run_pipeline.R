#!/usr/bin/env Rscript
# Harness: spec -> protocol -> clean -> analyse -> model -> visualise -> report -> package.
#
#   Rscript run_pipeline.R <spec.yaml> [--out=outputs]   start a new run
#   Rscript run_pipeline.R <spec.yaml> --eval [--out=…]  evaluation run (specs under evals/ or tests/ only)
#   Rscript run_pipeline.R --resume <run_dir>            continue a paused run after human approval
#   Rscript run_pipeline.R <spec> --eval --disable=z3,semantic   evaluation run with components switched off
#                                                        (architecture.yaml 'toggle'; never allowed for real analyses)
#   Rscript run_pipeline.R <spec> [--eval] --ledger=path    knowledge ledger to check the hypothesis against and
#                                                        record its outcome in (default knowledge/ledger.jsonl for
#                                                        analyses; evaluation runs use none unless one is given)
#
# Exit codes: 0 completed · 1 failed · 2 paused for approval · 3 integrity failure · 4 invalid spec/usage
#
# The harness, not the stages, decides whether a run is valid:
#   - preflight: the spec is checked against contracts.yaml, then Z3 discharges the 'spec'
#     obligations (framework/formal/theory/spec.smt2) and the 'learning' obligations (the spec's
#     hypothesis against the knowledge ledger, framework/formal/theory/learning.smt2), before anything runs
#   - a completed run that assessed a hypothesis appends its outcome to the ledger (framework/learn.R)
#   - inputs are snapshotted into <run_dir>/input/ (read-only) and hashed in manifest.json
#   - after each stage: structural contract check, then the validator, then Z3: a stage only
#     passes with exit code 0 AND a fresh, well-formed validation.json whose required checks all
#     pass AND a fresh formal/<stage>.json in which every required obligation got its expected
#     result (sat for consistency/witness, unsat for theorem/instance), and, for stages whose
#     contract lists 'semantic' checks, a fresh semantic/<stage>.json in which the OWL 2 RL
#     closure is consistent and every required SHACL shape holds and is non-vacuous
#   - integrity (inputs, code, earlier outputs and formal results) is verified after every stage
#     and before every exit
#   - checkpoints pause the run; continuing requires an approval record whose hashes match
#     what was reviewed (written by framework/approve.R, a human-only command)

source("framework/lib.R")
args <- commandArgs(trailingOnly = TRUE)
contracts <- load_contracts()
STAGES <- stage_names(contracts)
EXIT <- c(completed = 0, failed = 1, paused = 2, integrity_failure = 3, invalid = 4)

die_usage <- function(msg) { cat("ERROR:", msg, "\n"); quit(save = "no", status = EXIT[["invalid"]]) }
rand_hex <- function(n = 8) paste(sample(c(0:9, letters[1:6]), n, TRUE), collapse = "")

# Z3 proof obligations of one formal set (framework/formal/prove.R)
call_prover <- function(set, spec_file, rdir, nonce, log) {
  t0 <- Sys.time()
  code <- system2_env("Rscript", c("framework/formal/prove.R", set, shQuote(spec_file), shQuote(rdir)),
                  stdout = log, stderr = log,
                  env = c(paste0("EPI_ROOT=", normalizePath(".")), paste0("EPI_FORMAL_NONCE=", nonce)))
  list(code = code, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2))
}

# OWL 2 RL + SHACL checks of one semantic set (framework/semantic/check.py)
call_semantic <- function(set, spec_file, rdir, nonce, log) {
  t0 <- Sys.time()
  code <- system2_env(python_cmd(), c("-B", "framework/semantic/check.py", set, shQuote(spec_file), shQuote(rdir)),
                  stdout = log, stderr = log,
                  env = c(paste0("EPI_ROOT=", normalizePath(".")), paste0("EPI_SEMANTIC_NONCE=", nonce)))
  list(code = code, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2))
}
NEEDS_SEMANTIC <- any(vapply(contracts$stages, function(s) length(s$semantic) > 0, TRUE))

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
  disabled <- unlist(strsplit(sub("^--disable=", "", c(grep("^--disable=", args, value = TRUE), "--disable=")[1]), ","))
  disabled <- disabled[nzchar(disabled)]
  if (length(setdiff(disabled, COMPONENT_TOGGLES)))
    die_usage(paste("unknown component(s) to disable:", paste(setdiff(disabled, COMPONENT_TOGGLES), collapse = ", "),
                    "- allowed:", paste(COMPONENT_TOGGLES, collapse = ", ")))
  if (length(disabled) && !eval_mode) die_usage("--disable is only allowed for evaluation runs (--eval): a real analysis runs every component")
  ON <- setNames(!COMPONENT_TOGGLES %in% disabled, COMPONENT_TOGGLES)
  out_root  <- sub("^--out=", "", c(grep("^--out=", args, value = TRUE), "--out=outputs")[1])
  if (!file.exists(spec_path)) die_usage(paste("spec not found:", spec_path))
  spec <- read_yaml(spec_path)

  if (NEEDS_SEMANTIC && ON[["semantic"]] && !semantic_ready())
    die_usage("the semantic layer needs python3 with rdflib, pyshacl, owlrl and pyyaml (pip install rdflib pyshacl owlrl pyyaml)")
  errs <- check_spec(spec, contracts)
  if (length(errs)) { cat("INVALID SPEC\n", paste(" -", errs, collapse = "\n"), "\n"); quit(save = "no", status = EXIT[["invalid"]]) }
  # formal preflight: Z3 'spec' obligations on the spec as given, before a run folder exists
  pre_dir <- tempfile("epi-preflight-"); dir.create(pre_dir)
  if (ON[["z3"]]) {
  pre_nonce <- rand_hex(16)
  pre <- call_prover("spec", spec_path, pre_dir, pre_nonce, file.path(pre_dir, "spec_formal.log"))
  fe <- check_formal(pre_dir, "spec", contracts$formal_spec, pre_nonce, pre$code)
  if (length(fe)) {
    cat("INVALID SPEC (formal preflight, Z3)\n", paste(" -", fe, collapse = "\n"), "\n")
    cat(" (SMT-LIB file:", file.path(pre_dir, "formal", "spec.smt2"), ")\n")
    quit(save = "no", status = EXIT[["invalid"]])
  }
  }
  # the knowledge ledger: the hypothesis (or its revision) must be admissible given earlier outcomes
  ledger_target <- sub("^--ledger=", "", c(grep("^--ledger=", args, value = TRUE),
                                          paste0("--ledger=", if (eval_mode) "" else file.path("knowledge", "ledger.jsonl")))[1])
  if (eval_mode && nzchar(ledger_target) &&
      file.path(normalizePath(dirname(ledger_target), mustWork = FALSE), basename(ledger_target)) ==
      file.path(normalizePath("knowledge", mustWork = FALSE), "ledger.jsonl"))
    die_usage("evaluation runs never use the knowledge ledger of real analyses; give another --ledger=path")
  snapshot_ledger <- function(dest) {
    dir.create(dirname(dest), recursive = TRUE, showWarnings = FALSE)
    if (nzchar(ledger_target) && file.exists(ledger_target)) file.copy(ledger_target, dest, overwrite = TRUE) else file.create(dest)
  }
  snapshot_ledger(file.path(pre_dir, "input", "ledger.jsonl"))
  if (ON[["z3"]]) {
  lrn_nonce <- rand_hex(16)
  lp <- call_prover("learning", spec_path, pre_dir, lrn_nonce, file.path(pre_dir, "learning_formal.log"))
  le <- check_formal(pre_dir, "learning", contracts$formal_learning, lrn_nonce, lp$code)
  if (length(le)) {
    cat("INVALID HYPOTHESIS (knowledge ledger, Z3)\n", paste(" -", le, collapse = "\n"), "\n")
    cat(" (ledger:", if (nzchar(ledger_target)) ledger_target else "none", "; SMT-LIB file:", file.path(pre_dir, "formal", "learning.smt2"), ")\n")
    quit(save = "no", status = EXIT[["invalid"]])
  }
  }
  if (eval_mode && !grepl("/(evals/cases|tests)/", normalizePath(spec_path, winslash = "/")))
    die_usage("--eval is only allowed for specs under evals/cases/ or tests/; real analyses go through checkpoints")
  if (!file.exists(spec$data$raw_path)) die_usage(paste("raw data not found:", spec$data$raw_path))

  run_id  <- paste0(if (eval_mode) "eval-" else "", spec$analysis$id, "_", format(Sys.time(), "%Y%m%d-%H%M%S"), "_", rand_hex(4))
  dir.create(out_root, recursive = TRUE, showWarnings = FALSE)
  run_dir <- file.path(out_root, run_id)
  if (file.exists(run_dir) || !dir.create(run_dir)) die_usage(paste("run folder exists or cannot be created:", run_dir))
  for (d in c("input", "stages", "checkpoints", "approvals", "formal", "semantic")) dir.create(file.path(run_dir, d))

  raw_snap <- file.path(run_dir, "input", "raw.csv")
  if (!file.copy(spec$data$raw_path, raw_snap)) die_usage("could not snapshot raw data")
  snap_spec <- spec; snap_spec$data$raw_path <- raw_snap
  write_yaml(snap_spec, file.path(run_dir, "input", "spec.yaml"))
  snapshot_ledger(file.path(run_dir, "input", "ledger.jsonl"))
  Sys.chmod(file.path(run_dir, "input", c("raw.csv", "spec.yaml", "ledger.jsonl")), "0444")

  # formal record of the preflight, on the snapshot (the file the run actually uses)
  if (ON[["z3"]]) {
  spec_nonce <- rand_hex(16)
  sp <- call_prover("spec", file.path(run_dir, "input", "spec.yaml"), run_dir, spec_nonce, file.path(run_dir, "spec_formal.log"))
  fe <- check_formal(run_dir, "spec", contracts$formal_spec, spec_nonce, sp$code)
  if (length(fe)) die_usage(paste("formal preflight failed on the snapshot:", paste(fe, collapse = "; ")))
  Sys.chmod(file.path(run_dir, "formal", paste0("spec", c(".smt2", ".out", ".json"))), "0444")
  lrn_nonce <- rand_hex(16)
  lp <- call_prover("learning", file.path(run_dir, "input", "spec.yaml"), run_dir, lrn_nonce, file.path(run_dir, "learning_formal.log"))
  le <- check_formal(run_dir, "learning", contracts$formal_learning, lrn_nonce, lp$code)
  if (length(le)) die_usage(paste("learning check failed on the snapshot:", paste(le, collapse = "; ")))
  Sys.chmod(file.path(run_dir, "formal", paste0("learning", c(".smt2", ".out", ".json"))), "0444")
  }

  ch <- code_hashes()
  manifest <- list(
    run_id = run_id, mode = if (eval_mode) "evaluation" else "analysis",
    created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
    spec_source = spec_path, spec_md5 = md5(file.path(run_dir, "input", "spec.yaml")),
    raw_source = spec$data$raw_path, raw_source_md5 = md5(spec$data$raw_path),
    raw_md5 = md5(raw_snap), raw_bytes = file.size(raw_snap),
    raw_lines = length(readLines(raw_snap, warn = FALSE)),
    code_digest = code_digest(ch), code_files = ch, git = git_identity(),
    contracts_version = contracts$version, r_version = R.version.string, packages = package_versions(),
    solver = if (ON[["z3"]]) fromJSON(file.path(run_dir, "formal", "spec.json"))$solver else "not run (z3 disabled)",
    formal_spec = formal_digest(run_dir, "spec"),
    ledger_md5 = md5(file.path(run_dir, "input", "ledger.jsonl")), ledger_target = ledger_target,
    formal_learning = formal_digest(run_dir, "learning"),
    components = as.list(ON), disabled = I(names(ON)[!ON]))
  write_json(manifest, file.path(run_dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
  resuming <- FALSE
}

spec_snap <- file.path(run_dir, "input", "spec.yaml")
spec <- read_yaml(spec_snap)
eval_mode <- identical(manifest$mode, "evaluation")
ON <- components_of(manifest)
RUN_T0 <- Sys.time()

# every event is appended to log.jsonl and re-renders the live dashboard (framework/dashboard.R;
# EPI_DASHBOARD=0 switches rendering off). The dashboard only reads; a rendering error never stops a run.
DASHBOARD_ON <- !identical(Sys.getenv("EPI_DASHBOARD"), "0")
if (DASHBOARD_ON) source("framework/dashboard.R")
refresh_dashboard <- function(index = FALSE) if (DASHBOARD_ON) tryCatch({
  render_dashboard(run_dir, normalizePath("."))
  if (index) render_index(dirname(normalizePath(run_dir)), normalizePath("."))   # the run list: at start and end only
}, error = function(e) NULL)
log_event <- function(...) {
  ev <- list(time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), ...)
  cat(toJSON(ev, auto_unbox = TRUE), "\n", file = file.path(run_dir, "log.jsonl"), append = TRUE, sep = "")
  refresh_dashboard(index = isTRUE(ev$event %in% c("run_start", "resume", "checkpoint")))
}
step_start <- function(name, step) log_event(event = "step_start", stage = name, step = step)

completed_stages <- function() STAGES[file.exists(file.path(run_dir, "stages", paste0(STAGES, ".json")))]

integrity_errors <- function() {
  e <- character()
  if (!ON[["integrity"]]) return(e)
  if (md5(file.path(run_dir, "input", "raw.csv")) != manifest$raw_md5) e <- c(e, "input/raw.csv changed")
  if (md5(spec_snap) != manifest$spec_md5) e <- c(e, "input/spec.yaml changed")
  if (code_digest() != manifest$code_digest) e <- c(e, "pipeline code changed during the run")
  if (!same_json(formal_digest(run_dir, "spec"), manifest$formal_spec)) e <- c(e, "formal/spec.* changed")
  if (!is.null(manifest$ledger_md5) && md5(file.path(run_dir, "input", "ledger.jsonl")) != manifest$ledger_md5)
    e <- c(e, "input/ledger.jsonl changed")
  if (!is.null(manifest$formal_learning) && !same_json(formal_digest(run_dir, "learning"), manifest$formal_learning))
    e <- c(e, "formal/learning.* changed")
  for (s in completed_stages()) {
    rec <- fromJSON(file.path(run_dir, "stages", paste0(s, ".json")), simplifyVector = FALSE)
    if (!same_json(outputs_digest(run_dir, stage_of(contracts, s)), rec$outputs))
      e <- c(e, sprintf("outputs of '%s' changed after validation", s))
    if (!same_json(formal_digest(run_dir, s), rec$formal))
      e <- c(e, sprintf("formal results of '%s' changed after verification", s))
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
                  completed_stages = completed_stages(), run_dir = normalizePath(run_dir),
                  components = as.list(ON), seconds = round(as.numeric(difftime(Sys.time(), RUN_T0, units = "secs")), 2)),
             file.path(run_dir, "run_status.json"), auto_unbox = TRUE, pretty = TRUE)
  refresh_dashboard(index = TRUE)
  cat(sprintf("\n[%s] %s %s\n", toupper(status), manifest$run_id, message))
  if (length(details)) cat(paste(" -", details), sep = "\n")
  cat("Run folder:", run_dir, "\n")
  if (DASHBOARD_ON) cat("Dashboard: ", file.path(normalizePath(run_dir), "dashboard.html"), "\n", sep = "")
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
                outputs = outputs_digest(run_dir, stage_of(contracts, last)), formal = formal_digest(run_dir, last))
    if (!same_json(ap$hashes, now) || !same_json(cp$hashes, now))
      finish("failed", sprintf("approval for '%s' does not match the current artifacts; review again", last))
    log_event(event = "approval_verified", stage = last, approver = ap$approver)
  }
  todo <- setdiff(STAGES, done)
} else {
  log_event(event = "run_start", run_id = manifest$run_id, mode = manifest$mode)
  if (DASHBOARD_ON) cat("Follow the run: ", file.path(normalizePath(run_dir), "dashboard.html"), "\n", sep = "")
  todo <- STAGES
}

# ---------------------------------------------------------------------------
# stage loop
# ---------------------------------------------------------------------------
call_script <- function(stage, kind, nonce = "") {
  script <- file.path(stage$skill, "scripts", paste0(kind, ".R"))
  out_log <- file.path(run_dir, paste0(stage$dir, "_", kind, ".log"))
  t0 <- Sys.time()
  code <- system2_env("Rscript", c(script, shQuote(spec_snap), shQuote(run_dir)),
                  stdout = out_log, stderr = out_log,
                  env = c(paste0("EPI_ROOT=", normalizePath(".")), paste0("EPI_VALIDATION_NONCE=", nonce)))
  list(code = code, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2), log = out_log)
}

for (name in todo) {
  stage <- stage_of(contracts, name)
  cat(sprintf("-> %-10s", name))
  dir.create(file.path(run_dir, stage$dir), showWarnings = FALSE)
  step_start(name, "run")
  res <- call_script(stage, "run")
  log_event(event = "stage_run", stage = name, exit_code = res$code, seconds = res$secs)
  ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during stage '%s'", name), ie) }
  if (res$code != 0) {
    cat("FAILED\n"); cat(tail(readLines(res$log), 15), sep = "\n")
    finish("failed", sprintf("stage '%s' crashed (see %s)", name, res$log))
  }
  se <- if (ON[["contract_check"]]) check_outputs(run_dir, stage) else character()
  if (ON[["contract_check"]]) log_event(event = "stage_contract", stage = name, problems = se)
  if (length(se)) { cat("CONTRACT\n"); finish("failed", sprintf("stage '%s' violates its contract", name), se) }

  if (ON[["validator"]]) {
  step_start(name, "validator")
  unlink(file.path(run_dir, stage$dir, "validation.json"))
  nonce <- rand_hex(16)
  val <- call_script(stage, "validate", nonce)
  ve <- check_validation(run_dir, stage, nonce, val$code)
  log_event(event = "stage_validate", stage = name, exit_code = val$code, seconds = val$secs, problems = ve)
  ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during validation of '%s'", name), ie) }
  if (length(ve)) { cat("INVALID\n"); finish("failed", sprintf("validation of '%s' failed", name), ve) }
  }

  # Z3: the stage's proof obligations (framework/formal/theory/<stage>.smt2)
  if (ON[["z3"]]) {
  step_start(name, "z3")
  unlink(file.path(run_dir, "formal", paste0(name, c(".smt2", ".out", ".json"))))
  fnonce <- rand_hex(16)
  pr <- call_prover(name, spec_snap, run_dir, fnonce, file.path(run_dir, paste0(stage$dir, "_formal.log")))
  fe <- check_formal(run_dir, name, stage$formal, fnonce, pr$code)
  log_event(event = "stage_formal", stage = name, exit_code = pr$code, seconds = pr$secs, problems = fe)
  ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during formal verification of '%s'", name), ie) }
  if (length(fe)) { cat("UNPROVED\n"); finish("failed", sprintf("formal verification of '%s' failed (see formal/%s.json)", name, name), fe) }
  }

  # OWL 2 RL + SHACL: the stage's semantic checks (framework/semantic/shapes/), if the contract lists any
  if (length(stage$semantic) && ON[["semantic"]]) {
    dir.create(file.path(run_dir, "semantic"), showWarnings = FALSE)
    step_start(name, "semantic")
    unlink(file.path(run_dir, "semantic", paste0(name, SEMANTIC_FILES)))
    snonce <- rand_hex(16)
    sm <- call_semantic(name, spec_snap, run_dir, snonce, file.path(run_dir, paste0(stage$dir, "_semantic.log")))
    se2 <- check_semantic(run_dir, name, stage$semantic, snonce, sm$code)
    log_event(event = "stage_semantic", stage = name, exit_code = sm$code, seconds = sm$secs, problems = se2)
    ie <- integrity_errors(); if (length(ie)) { cat("INTEGRITY\n"); finish("integrity_failure", sprintf("during semantic checks of '%s'", name), ie) }
    if (length(se2)) { cat("NONCONFORMING\n"); finish("failed", sprintf("semantic checks of '%s' failed (see semantic/%s.json)", name, name), se2) }
  }

  outs <- outputs_digest(run_dir, stage)
  fdig <- formal_digest(run_dir, name)
  write_json(list(stage = name, validated = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), outputs = outs, formal = fdig),
             file.path(run_dir, "stages", paste0(name, ".json")), auto_unbox = TRUE, pretty = TRUE)
  Sys.chmod(list.files(file.path(run_dir, stage$dir), full.names = TRUE, recursive = TRUE), "0444")
  if (ON[["z3"]]) Sys.chmod(file.path(run_dir, "formal", paste0(name, c(".smt2", ".out", ".json"))), "0444")
  if (length(stage$semantic) && ON[["semantic"]]) Sys.chmod(file.path(run_dir, "semantic", paste0(name, SEMANTIC_FILES)), "0444")
  log_event(event = "stage_done", stage = name)
  cat("ok\n")

  if (name %in% unlist(spec$checkpoints) && !eval_mode) {
    hashes <- list(raw_md5 = manifest$raw_md5, spec_md5 = manifest$spec_md5, code_digest = code_digest(), outputs = outs, formal = fdig)
    write_json(list(stage = name, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), hashes = hashes),
               file.path(run_dir, "checkpoints", paste0(name, ".json")), auto_unbox = TRUE, pretty = TRUE)
    formal_line <- sprintf("- `formal/%s.json`: %d Z3 obligations discharged (instance: `formal/%s.smt2`)",
                           name, length(stage$formal), name)
    review <- switch(name,
      protocol = c("- `00_protocol/protocol.md`: is this the question you want answered (PECO, time frame,",
                   "  effect measure, decision rule)? It is locked from here on.",
                   "- `00_protocol/question.json`: the operational definitions the analysis will apply",
                   "- `00_protocol/data_dictionary.csv`: definitions of every variable the run will produce"),
      clean = c("- `01_clean/cleaning_report.json`: are the counts plausible?",
                "- `01_clean/flags.csv`: anomalies that need a decision",
                "- `01_clean/ledger.csv`: every transformation, for spot checks"),
      model = c("- `03_model/estimates.csv` and `03_model/model_report.json`: fit window, warnings,",
                "  and the onset-completeness diagnostic (`completeness_trend`)"),
      sprintf("- `%s/`", stage$dir))
    review <- c(review, formal_line,
                if (length(stage$semantic)) sprintf("- `semantic/%s.json`: %d OWL/SHACL checks passed (knowledge graph: `semantic/%s.kg.nt`)",
                                                    name, length(stage$semantic), name))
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
# a completed run that assessed a hypothesis adds its outcome to the knowledge ledger (framework/learn.R)
if (!is.null(spec$hypothesis) && nzchar(manifest$ledger_target %||% "")) {
  lr <- suppressWarnings(system2_env("Rscript", c("framework/learn.R", "record", shQuote(run_dir), paste0("--ledger=", shQuote(manifest$ledger_target))),
                                 stdout = TRUE, stderr = TRUE, env = paste0("EPI_ROOT=", normalizePath("."))))
  log_event(event = "ledger_record", ledger = manifest$ledger_target, exit_code = attr(lr, "status") %||% 0L, output = paste(lr, collapse = " "))
  cat(paste(lr, collapse = "\n"), "\n")
}
finish("completed")
