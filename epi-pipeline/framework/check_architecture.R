#!/usr/bin/env Rscript
# Proves with Z3 that the architecture model (architecture.yaml) is well formed and agrees with the
# code (framework/formal/theory/architecture.smt2), and keeps docs/ARCHITECTURE_MODEL.md in step.
#
#   Rscript framework/check_architecture.R            prove; fail if docs/ARCHITECTURE_MODEL.md is stale
#   Rscript framework/check_architecture.R --render   prove and (re)write docs/ARCHITECTURE_MODEL.md
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
source("framework/lib.R")   # PATH (Rscript, z3) and system2_env
render <- "--render" %in% commandArgs(trailingOnly = TRUE)
tmp <- tempfile("epi-arch-"); dir.create(tmp)
invisible(suppressWarnings(system2_env("Rscript", c("framework/formal/prove.R", "architecture", "none", shQuote(tmp)), stdout = TRUE, stderr = TRUE,
        env = c(paste0("EPI_ROOT=", normalizePath(".")), "EPI_FORMAL_NONCE=architecture"))))
res <- fromJSON(file.path(tmp, "formal", "architecture.json"), simplifyVector = FALSE)
for (o in res$obligations) cat(sprintf("%-42s %-11s expected %-5s got %-7s %s\n", o$id, o$kind, o$expect, o$got,
                                       if (isTRUE(o$passed)) "ok" else "FAILED"))
if (length(res$errors)) cat("errors:", paste(unlist(res$errors), collapse = " | "), "\n")

arch <- read_yaml("architecture.yaml")
cell <- function(x) if (length(x)) paste(unlist(x), collapse = ", ") else "–"
md <- c("# Architecture model (v0.4)", "",
        "Generated from `architecture.yaml` by `Rscript framework/check_architecture.R --render`. Do not edit by hand.", "",
        sprintf("Model checked with Z3 (`framework/formal/theory/architecture.smt2`): %s.",
                if (isTRUE(res$passed)) "well formed and consistent with the harness" else "NOT PROVED"), "",
        sprintf("Stage gate (after every stage, in order): %s.", paste(unlist(arch$stage_gate), collapse = " → ")), "",
        "| component | layer | acts | toggle | guarantees | audits | status |", "|---|---|---|---|---|---|---|",
        vapply(arch$components, function(c) sprintf("| **%s**: %s | %s | %s | %s | %s | %s | %s |", c$id, c$name, c$layer,
               cell(c$acts), if (is.null(c$toggle)) "–" else paste0("`", c$toggle, "`"), cell(c$guarantees), cell(c$audits), c$status), ""),
        "", "What each component checks:", "",
        vapply(arch$components, function(c) sprintf("- **%s** (reads %s): %s.", c$id, cell(c$reads), c$checks), ""))
doc <- "docs/ARCHITECTURE_MODEL.md"
stale <- !file.exists(doc) || !identical(readLines(doc, warn = FALSE), md)
if (render) { writeLines(md, doc); stale <- FALSE; cat("wrote", doc, "\n") }
if (stale) cat("docs/ARCHITECTURE_MODEL.md is out of date: run Rscript framework/check_architecture.R --render\n")
ok <- isTRUE(res$passed) && !stale
cat(if (ok) sprintf("Architecture proved: %d components (%d switchable).\n", length(arch$components),
                    sum(vapply(arch$components, function(c) !is.null(c$toggle), TRUE))) else "ARCHITECTURE NOT PROVED\n")
quit(save = "no", status = if (ok) 0 else 1)
