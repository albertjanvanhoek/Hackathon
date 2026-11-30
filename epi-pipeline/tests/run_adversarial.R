#!/usr/bin/env Rscript
# Runs the adversarial probes in tests/adversarial/probes.R, each in its own disposable copy
# of the pipeline. Exits 1 if any probe does not get the expected (defensive) outcome.
#
#   Rscript tests/run_adversarial.R              all probes
#   Rscript tests/run_adversarial.R id1 id2      selected probes
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
`%||%` <- function(a, b) if (is.null(a)) b else a
root <- normalizePath(".")
PROBES <- list()
probe <- function(id, stage, finding, description, fn)
  PROBES[[id]] <<- list(id = id, stage = stage, finding = finding, description = description, fn = fn)

copy_pipeline <- function() {
  dst <- file.path(tempfile("epi-probe-"), "epi-pipeline"); dir.create(dst, recursive = TRUE)
  for (p in c("run_pipeline.R", "contracts.yaml", "dictionary.yaml", "requirements.yaml", "architecture.yaml", "framework", "skills", "specs", "data", "docs"))
    file.copy(file.path(root, p), dst, recursive = TRUE)
  dir.create(file.path(dst, "evals"))
  for (p in c("expected.yaml", "score.R", "simulate.R", "calibration.R", "baseline.json", "cases"))
    if (file.exists(file.path(root, "evals", p))) file.copy(file.path(root, "evals", p), file.path(dst, "evals"), recursive = TRUE)
  dir.create(file.path(dst, "tests", "adversarial"), recursive = TRUE)
  file.copy(file.path(root, "tests", "adversarial", "probes.R"), file.path(dst, "tests", "adversarial"))
  dst
}
run_r <- function(script, args = character()) {
  out <- suppressWarnings(system2("Rscript", c(script, args), stdout = TRUE, stderr = TRUE, stdin = "/dev/null"))
  list(code = attr(out, "status") %||% 0L, out = out)
}
run_harness <- function(spec, ...) {
  r <- run_r("run_pipeline.R", c(spec, ...))
  line <- grep("^Run folder:", r$out, value = TRUE)
  r$run_dir <- if (length(line)) trimws(sub("^Run folder:", "", tail(line, 1))) else NA
  r$status <- if (!is.na(r$run_dir) && file.exists(file.path(r$run_dir, "run_status.json")))
    fromJSON(file.path(r$run_dir, "run_status.json")) else list(status = "none", completed_stages = character(), details = r$out)
  r
}

source(file.path(root, "tests", "adversarial", "probes.R"))
ids <- commandArgs(trailingOnly = TRUE)
if (!length(ids)) ids <- names(PROBES)
unknown <- setdiff(ids, names(PROBES)); if (length(unknown)) stop("unknown probe(s): ", paste(unknown, collapse = ", "))
if (!dir.exists(file.path(root, "evals", "cases"))) stop("run Rscript evals/simulate.R first")

results <- lapply(ids, function(id) {
  p <- PROBES[[id]]; dir <- copy_pipeline(); old <- setwd(dir)
  t0 <- Sys.time()
  res <- tryCatch(p$fn(), error = function(e) list(ok = FALSE, detail = paste("probe error:", conditionMessage(e))))
  setwd(old); unlink(dirname(dir), recursive = TRUE)
  cat(sprintf("%s %-30s %-4s %-9s %5.1fs  %s\n", if (isTRUE(res$ok)) "PASS" else "FAIL", id, p$finding, p$stage,
              as.numeric(difftime(Sys.time(), t0, units = "secs")), res$detail))
  data.frame(probe = id, finding = p$finding, stage = p$stage, passed = isTRUE(res$ok), detail = res$detail)
})
tab <- do.call(rbind, results)
cat(sprintf("\n%d / %d probes passed\n", sum(tab$passed), nrow(tab)))
if (!all(tab$passed)) quit(save = "no", status = 1)
