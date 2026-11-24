#!/usr/bin/env Rscript
# Deterministic runner: spec -> clean -> analyse -> model -> visualise -> report.
#
# Usage (from the epi-pipeline/ folder):
#   Rscript run_pipeline.R <spec.yaml> [--approve=clean,model] [--auto] [--out=outputs]
#
# Guardrails built in:
#   - every stage is followed by its validator; a failed validator stops the run
#   - stages listed under `checkpoints` in the spec pause the run for human review
#     unless approved with --approve=<stage> (or --auto, used by the evals)
#   - the raw data file is checksummed before and after; any change fails the run
#   - every step is appended to <run_dir>/log.jsonl

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })

args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 1) stop("usage: Rscript run_pipeline.R <spec.yaml> [--approve=a,b] [--auto] [--out=dir]")
spec_path <- args[1]
opt <- function(name, default = NULL) {
  hit <- grep(paste0("^--", name, "(=|$)"), args, value = TRUE)
  if (!length(hit)) return(default)
  val <- sub(paste0("^--", name, "=?"), "", hit[1])
  if (val == "") TRUE else val
}
auto     <- isTRUE(opt("auto", FALSE))
approved <- strsplit(as.character(opt("approve", "")), ",")[[1]]
out_root <- opt("out", "outputs")

spec <- read_yaml(spec_path)
stages <- c("clean", "analyse", "model", "visualise", "report")
stage_dir <- c(clean = "01_clean", analyse = "02_analyse", model = "03_model",
               visualise = "04_visualise", report = "05_report")
checkpoints <- unlist(spec$checkpoints)

run_id  <- paste0(spec$analysis$id, "_", format(Sys.time(), "%Y%m%d-%H%M%S"))
run_dir <- file.path(out_root, run_id)
dir.create(run_dir, recursive = TRUE, showWarnings = FALSE)
invisible(file.copy(spec_path, file.path(run_dir, "spec.yaml")))

log_event <- function(...) {
  ev <- list(time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), ...)
  cat(toJSON(ev, auto_unbox = TRUE), "\n", file = file.path(run_dir, "log.jsonl"), append = TRUE, sep = "")
}
md5 <- function(p) unname(tools::md5sum(p))

raw_path <- spec$data$raw_path
if (!file.exists(raw_path)) stop("Raw data not found: ", raw_path)
raw_md5_before <- md5(raw_path)
log_event(event = "run_start", run_id = run_id, spec = spec_path,
          spec_md5 = md5(spec_path), raw_path = raw_path, raw_md5 = raw_md5_before,
          r_version = R.version.string, approved = approved, auto = auto)

finish <- function(status, code, message = "") {
  log_event(event = "run_end", status = status, message = message)
  write_json(list(run_id = run_id, status = status, message = message,
                  run_dir = normalizePath(run_dir)),
             file.path(run_dir, "run_status.json"), auto_unbox = TRUE, pretty = TRUE)
  cat(sprintf("\n[%s] %s %s\nRun folder: %s\n", toupper(status), run_id, message, run_dir))
  quit(save = "no", status = code)
}

call_script <- function(stage, kind) {
  script <- file.path("skills", paste0("epi-", stage), "scripts", paste0(kind, ".R"))
  out_log <- file.path(run_dir, paste0(stage_dir[[stage]], "_", kind, ".log"))
  t0 <- Sys.time()
  code <- system2("Rscript", c(script, shQuote(file.path(run_dir, "spec.yaml")), shQuote(run_dir)),
                  stdout = out_log, stderr = out_log)
  list(code = code, secs = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 2), log = out_log)
}

for (stage in stages) {
  cat(sprintf("-> %-10s", stage))
  res <- call_script(stage, "run")
  log_event(event = "stage_run", stage = stage, exit_code = res$code, seconds = res$secs)
  if (res$code != 0) {
    cat("FAILED\n"); cat(tail(readLines(res$log), 15), sep = "\n")
    finish("failed", 1, sprintf("stage '%s' crashed (see %s)", stage, res$log))
  }
  val <- call_script(stage, "validate")
  vjson <- file.path(run_dir, stage_dir[[stage]], "validation.json")
  failed_checks <- if (file.exists(vjson)) {
    v <- fromJSON(vjson); v$checks$name[!v$checks$passed]
  } else "validator produced no validation.json"
  log_event(event = "stage_validate", stage = stage, exit_code = val$code,
            failed_checks = failed_checks)
  if (val$code != 0) {
    cat("INVALID\n"); cat("   failed checks:", paste(failed_checks, collapse = "; "), "\n")
    finish("failed", 1, sprintf("validator for '%s' failed", stage))
  }
  cat("ok\n")

  if (stage %in% checkpoints && !(auto || stage %in% approved)) {
    cp <- file.path(run_dir, "CHECKPOINT.md")
    writeLines(c(
      sprintf("# Checkpoint after stage: %s", stage), "",
      "The pipeline paused for human review. Look at:", "",
      sprintf("- `%s/`", stage_dir[[stage]]),
      if (stage == "clean") c("- `01_clean/cleaning_report.json`: are the counts plausible?",
                              "- `01_clean/flags.csv`: are the automatic corrections acceptable?"),
      if (stage == "model") c("- `03_model/estimates.csv` and `03_model/model_report.json`:",
                              "  is the fit window sensible, are there warnings?"),
      "", "If acceptable, rerun with approval:", "",
      sprintf("    Rscript run_pipeline.R %s --approve=%s", spec_path,
              paste(unique(c(approved[approved != ""], stage)), collapse = ","))
    ), cp)
    log_event(event = "checkpoint", stage = stage)
    finish("paused", 2, sprintf("waiting for approval of '%s' (see %s)", stage, cp))
  }
}

if (md5(raw_path) != raw_md5_before) finish("failed", 1, "RAW DATA CHANGED DURING RUN")
finish("completed", 0)
