#!/usr/bin/env Rscript
# Proves with Z3 that the formalised request (requirements.yaml) is fully traced:
# every part of the request has requirements; every requirement is implemented by existing
# files and verified by existing checks, obligations, probes or scripts
# (framework/formal/theory/requirements.smt2). Also keeps docs/REQUIREMENTS.md in step.
#
#   Rscript framework/check_requirements.R            prove; fail if docs/REQUIREMENTS.md is stale
#   Rscript framework/check_requirements.R --render   prove and (re)write docs/REQUIREMENTS.md
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
source("framework/lib.R")   # PATH (Rscript, z3) and system2_env
render <- "--render" %in% commandArgs(trailingOnly = TRUE)
tmp <- tempfile("epi-req-"); dir.create(tmp)
code <- system2_env("Rscript", c("framework/formal/prove.R", "requirements", "none", shQuote(tmp)), stdout = TRUE, stderr = TRUE,
                env = c(paste0("EPI_ROOT=", normalizePath(".")), "EPI_FORMAL_NONCE=requirements"))
res <- fromJSON(file.path(tmp, "formal", "requirements.json"), simplifyVector = FALSE)
for (o in res$obligations) cat(sprintf("%-32s %-11s expected %-5s got %-7s %s\n", o$id, o$kind, o$expect, o$got,
                                       if (isTRUE(o$passed)) "ok" else "FAILED"))
for (d in res$requirements) {
  if (length(d$missing_files)) cat(sprintf("  %s: missing files: %s\n", d$id, paste(unlist(d$missing_files), collapse = ", ")))
  if (length(d$unresolved)) cat(sprintf("  %s: unresolved verification: %s\n", d$id, paste(unlist(d$unresolved), collapse = ", ")))
}
if (length(res$errors)) cat("errors:", paste(unlist(res$errors), collapse = " | "), "\n")

rq <- read_yaml("requirements.yaml")
groups <- c(question = "Formal research question (PECO)", z3 = "Z3 from start to finish", fair = "FAIR by design (RO-Crate)",
            adapt = "Adapt everything", formalise_request = "Formalise the request",
            semantic = "Semantic layer: OWL + SHACL (v0.3)",
            architecture = "Architecture model and ablation experiment (v0.4)",
            interface = "Interface: live run dashboard (v0.5)",
            authoring = "Authoring: proof-checked core and author-time faults (v0.6)",
            learning = "Hypothesis and learning loop (v0.8)",
            observation = "Messy observation processes: missing onsets, reporting delay, report date (v0.9)")
md <- c("# Requirements (v0.9)", "",
        "Generated from `requirements.yaml` by `Rscript framework/check_requirements.R --render`. Do not edit by hand.", "",
        "## The request (26 Nov 2026)", "", paste(">", rq$request), "",
        if (!is.null(rq$request_semantic)) c("## The request (30 Nov 2026)", "", paste(">", rq$request_semantic), ""),
        if (!is.null(rq$request_architecture)) c("## The request (30 Nov 2026, later)", "", paste(">", rq$request_architecture), ""),
        if (!is.null(rq$request_interface)) c("## The request (1 Dec 2026)", "", paste(">", rq$request_interface), ""),
        if (!is.null(rq$request_authoring)) c("## The request (5 Dec 2026)", "", paste(">", rq$request_authoring), ""),
        if (!is.null(rq$request_learning)) c("## The request (6 Dec 2026)", "", paste(">", rq$request_learning), ""),
        if (!is.null(rq$request_observation)) c("## The request (9 Dec 2026)", "", paste(">", rq$request_observation), ""),
        sprintf("Traceability proved with Z3 (`framework/formal/theory/requirements.smt2`): %s.",
                if (isTRUE(res$passed)) "every part of the request is covered; every requirement is implemented and verified" else "NOT PROVED"), "")
for (g in names(groups)) {
  rs <- Filter(function(r) identical(r$group, g), rq$requirements)
  md <- c(md, sprintf("## %s", groups[[g]]), "", "| id | requirement | implemented by | verified by |", "|---|---|---|---|",
          vapply(rs, function(r) sprintf("| %s | %s | %s | %s |", r$id, r$text,
                 paste0("`", unlist(r$implemented_by), "`", collapse = "<br>"),
                 paste0("`", unlist(r$verified_by), "`", collapse = "<br>")), ""), "")
}
doc <- "docs/REQUIREMENTS.md"
stale <- !file.exists(doc) || !identical(readLines(doc, warn = FALSE), md)
if (render) { writeLines(md, doc); stale <- FALSE; cat("wrote", doc, "\n") }
if (stale) cat("docs/REQUIREMENTS.md is out of date: run Rscript framework/check_requirements.R --render\n")
ok <- isTRUE(res$passed) && !stale
cat(if (ok) sprintf("Requirements proved: %d requirements, all implemented and verified.\n", length(rq$requirements)) else "REQUIREMENTS NOT PROVED\n")
quit(save = "no", status = if (ok) 0 else 1)
