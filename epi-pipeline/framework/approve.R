#!/usr/bin/env Rscript
# HUMAN-ONLY: approve a paused checkpoint.
#
#   Rscript framework/approve.R <run_dir> <stage> --by "Name" [--note "text"]
#
# Writes <run_dir>/approvals/<stage>.json binding the approval to the hashes of the
# input data, spec, pipeline code, the stage outputs that were reviewed and the stage's
# Z3 results (formal/<stage>.*).
# Any later change to those invalidates the approval (run_pipeline.R --resume refuses).
#
# The confirmation is read from the controlling terminal (/dev/tty). Agent shells
# normally have no terminal, so agents cannot complete this step. That is a practical
# barrier, not an authentication system: the name given with --by is not verified.
# Agent harnesses should additionally deny this command (see framework/TOOL_POLICY.md).

source("framework/lib.R")
args <- commandArgs(trailingOnly = TRUE)
opt <- function(flag) { i <- match(flag, args); if (is.na(i) || i == length(args)) NULL else args[i + 1] }
if (length(args) < 2) stop("usage: Rscript framework/approve.R <run_dir> <stage> --by \"Name\" [--note \"text\"]")
run_dir <- args[1]; stage_name <- args[2]
by <- opt("--by"); note <- opt("--note") %||% ""
refuse <- function(...) { cat("REFUSED:", sprintf(...), "\n"); quit(save = "no", status = 1) }
if (is.null(by) || !nzchar(by)) refuse("--by \"Your Name\" is required")

contracts <- load_contracts()
manifest <- fromJSON(file.path(run_dir, "manifest.json"), simplifyVector = FALSE)
status <- fromJSON(file.path(run_dir, "run_status.json"))
cp_path <- file.path(run_dir, "checkpoints", paste0(stage_name, ".json"))
if (!identical(status$status, "paused") || !file.exists(cp_path)) refuse("run is not paused at a checkpoint for '%s'", stage_name)
if (tail(status$completed_stages, 1) != stage_name) refuse("run is paused at '%s', not '%s'", tail(status$completed_stages, 1), stage_name)
if (file.exists(file.path(run_dir, "approvals", paste0(stage_name, ".json")))) refuse("'%s' is already approved", stage_name)

now <- list(raw_md5 = md5(file.path(run_dir, "input", "raw.csv")),
            spec_md5 = md5(file.path(run_dir, "input", "spec.yaml")),
            code_digest = code_digest(),
            outputs = outputs_digest(run_dir, stage_of(contracts, stage_name)),
            formal = formal_digest(run_dir, stage_name))
cp <- fromJSON(cp_path, simplifyVector = FALSE)
if (now$raw_md5 != manifest$raw_md5 || now$spec_md5 != manifest$spec_md5) refuse("input data or spec changed since the run started")
if (!same_json(cp$hashes, now)) refuse("artifacts changed since the checkpoint was created; start a new run")

tty <- tryCatch(file("/dev/tty", open = "r+"), error = function(e) NULL, warning = function(w) NULL)
if (is.null(tty)) refuse("approval needs a human at an interactive terminal (no /dev/tty available)")
cat(sprintf("\nApproving stage '%s' of run %s as \"%s\".\nReviewed outputs:\n", stage_name, manifest$run_id, by),
    paste0("  ", names(now$outputs), "  ", unlist(now$outputs), "\n"), file = tty, sep = "")
cat("Type the stage name to confirm: ", file = tty)
answer <- trimws(readLines(tty, n = 1))
close(tty)
if (!identical(answer, stage_name)) refuse("confirmation did not match")

dir.create(file.path(run_dir, "approvals"), showWarnings = FALSE)
write_json(list(stage = stage_name, approver = by, note = note,
                time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                method = "terminal confirmation (name not authenticated)", hashes = now),
           file.path(run_dir, "approvals", paste0(stage_name, ".json")), auto_unbox = TRUE, pretty = TRUE)
cat(sprintf("Approved '%s'. Continue with: Rscript run_pipeline.R --resume %s\n", stage_name, run_dir))
