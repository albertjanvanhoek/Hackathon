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
# The confirmation is read from the terminal (/dev/tty; on Windows the console). Agent shells
# normally have no terminal, so agents cannot complete this step. That is a practical
# barrier, not an authentication system: the name given with --by is not verified.
# Agent harnesses should additionally deny this command (see framework/TOOL_POLICY.md).
# The dashboard offers a second human-only route (an Approve button behind a PIN); see framework/approval.R.

source("framework/lib.R")
source("framework/approval.R")   # the checks and the record, shared with the dashboard
args <- commandArgs(trailingOnly = TRUE)
opt <- function(flag) { i <- match(flag, args); if (is.na(i) || i == length(args)) NULL else args[i + 1] }
if (length(args) < 2) stop("usage: Rscript framework/approve.R <run_dir> <stage> --by \"Name\" [--note \"text\"]")
run_dir <- args[1]; stage_name <- args[2]
by <- opt("--by"); note <- opt("--note") %||% ""
refuse <- function(...) { cat("REFUSED:", sprintf(...), "\n"); quit(save = "no", status = 1) }
if (is.null(by) || !nzchar(by)) refuse("--by \"Your Name\" is required")

if (!file.exists(file.path(run_dir, "checkpoints", paste0(stage_name, ".json")))) refuse("run is not paused at a checkpoint for '%s'", stage_name)
now <- approval_hashes(run_dir, stage_name)
why <- approval_problem(run_dir, stage_name, now)
if (!is.null(why)) refuse("%s", why)
manifest <- fromJSON(file.path(run_dir, "manifest.json"), simplifyVector = FALSE)

term <- human_terminal()
if (is.null(term)) refuse("approval needs a human at an interactive terminal (no terminal available)")
cat(sprintf("\nApproving stage '%s' of run %s as \"%s\".\nReviewed outputs:\n", stage_name, manifest$run_id, by),
    paste0("  ", names(now$outputs), "  ", unlist(now$outputs), "\n"), file = term$output, sep = "")
answer <- ask_human(term, "Type the stage name to confirm: ")
if (!identical(answer, stage_name)) refuse("confirmation did not match")

approval_write(run_dir, stage_name, by, note, "terminal confirmation (name not authenticated)", now)
cat(sprintf("Approved '%s'. Continue with: Rscript run_pipeline.R --resume %s\n", stage_name, run_dir))
