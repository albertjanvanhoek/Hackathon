#!/usr/bin/env Rscript
# The knowledge ledger: what earlier runs found about the hypotheses they tested (v0.8).
#
#   Rscript framework/learn.R record <run_dir> [--ledger=knowledge/ledger.jsonl]
#       Append the hypothesis outcome of a completed run. Called by run_pipeline.R at the end of
#       every completed run whose spec states a hypothesis. Refuses evaluation runs for the default
#       ledger, runs already recorded, incomplete runs and a ledger whose hash chain is broken.
#   Rscript framework/learn.R status [--ledger=knowledge/ledger.jsonl] [--out=<dir>]
#       Write THEORY.md (the state of knowledge: every hypothesis lineage, its versions and the
#       evidence on each) and theory.smt2 (the same as SMT-LIB: observations as definitions, one query
#       per lineage), run Z3 on theory.smt2 and check that it agrees with THEORY.md.
#
# The ledger is append-only and hash-chained (each entry carries the hash of the one before it).
# Revisions are not written here: a revised hypothesis is a new spec, which the 'learning'
# obligations (framework/formal/theory/learning.smt2) admit only if it cites and accounts for the
# evidence in this ledger.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
root <- Sys.getenv("EPI_ROOT", ".")
source(file.path(root, "framework", "formal", "smt.R"))
source(file.path(root, "framework", "formal", "facts.R"))
`%||%` <- function(a, b) if (is.null(a)) b else a
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default) { v <- grep(paste0("^--", name, "="), args, value = TRUE); if (length(v)) sub("^--[a-z]+=", "", v[1]) else default }
DEFAULT_LEDGER <- file.path("knowledge", "ledger.jsonl")
ledger <- opt("ledger", DEFAULT_LEDGER)
die <- function(...) { cat("learn:", sprintf(...), "\n"); quit(save = "no", status = 1) }
KINDS <- c(at_least = 1L, at_most = 2L, between = 3L, outside = 4L)
outcome_of <- function(reg, lo, hi, drift) {   # the rule of core.smt2 hyp_outcome_of
  a <- reg$a; b <- reg$b
  inside <- switch(reg$kind, at_least = lo >= a, at_most = hi <= a, between = a <= lo && hi <= b, outside = hi < a || lo > b)
  disjoint <- switch(reg$kind, at_least = hi < a, at_most = lo > a, between = hi < a || lo > b, outside = a <= lo && hi <= b)
  if (isTRUE(drift)) "not_assessable" else if (inside) "supported" else if (disjoint) "contradicted" else "inconclusive"
}
region_txt <- function(reg) switch(reg$kind, at_least = sprintf("r >= %s", format(reg$a)), at_most = sprintf("r <= %s", format(reg$a)),
                                   between = sprintf("%s <= r <= %s", format(reg$a), format(reg$b)),
                                   outside = sprintf("r < %s or r > %s", format(reg$a), format(reg$b)))
content_of <- function(reg) { inside <- switch(reg$kind, at_least = 1 - reg$a, at_most = reg$a + 1, between = reg$b - reg$a,
                                                outside = 2 - (reg$b - reg$a)); round(1 - inside / 2, 4) }

cmd <- args[1] %||% ""
if (cmd == "record") {
  run_dir <- args[2] %||% die("usage: learn.R record <run_dir> [--ledger=path]")
  rd <- function(...) file.path(run_dir, ...)
  if (!file.exists(rd("manifest.json"))) die("not a run folder: %s", run_dir)
  manifest <- fromJSON(rd("manifest.json"), simplifyVector = FALSE)
  abs_path <- function(p) { p <- path.expand(p); if (!startsWith(p, "/")) p <- file.path(getwd(), p)
                            file.path(normalizePath(dirname(p), mustWork = FALSE), basename(p)) }
  if (identical(manifest$mode, "evaluation") && abs_path(ledger) == abs_path(file.path(root, DEFAULT_LEDGER)))
    die("evaluation runs are never recorded in the default ledger; give --ledger=<path>")
  contracts <- read_yaml(file.path(root, "contracts.yaml"))
  stages <- vapply(contracts$stages, `[[`, "", "name")
  if (!all(file.exists(rd("stages", paste0(stages, ".json"))))) die("run %s has not completed every stage", basename(run_dir))
  res <- fromJSON(rd("05_report", "results.json"), simplifyVector = FALSE)
  h <- res$hypothesis
  if (!isTRUE(h$present)) { cat("learn: no hypothesis in this run; nothing recorded\n"); quit(save = "no", status = 0) }
  L <- read_ledger(ledger)
  if (!ledger_chain_ok(L)) die("ledger %s: hash chain broken; refusing to append", ledger)
  if (any(vapply(L, function(e) identical(e$run_id, manifest$run_id), TRUE))) die("run %s is already in the ledger", manifest$run_id)
  sg <- function(x) signif(as.numeric(x), 10)
  drift <- isTRUE(fromJSON(rd("03_model", "model_report.json"))$completeness_trend$drift)
  reg <- list(kind = h$region$kind, a = sg(h$region$a), b = sg(h$region$b))
  entry <- list(seq = length(L) + 1L, recorded = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"), run_id = manifest$run_id,
                mode = manifest$mode, analysis = res$question,
                hypothesis = list(id = h$id, version = as.integer(h$version), statement = h$statement, region = reg,
                                  revises = h$revises %||% "", accounts_for = as.list(unlist(h$accounts_for))),
                estimate = list(estimate = sg(h$estimate), lower = sg(h$lower), upper = sg(h$upper)),
                drift = drift, outcome = h$outcome,
                sources = list(question_md5 = unname(tools::md5sum(rd("00_protocol", "question.json"))),
                               results_md5 = unname(tools::md5sum(rd("05_report", "results.json"))),
                               ledger_snapshot_md5 = unname(tools::md5sum(rd("input", "ledger.jsonl")))),
                prev = if (length(L)) L[[length(L)]]$hash else "genesis")
  if (!identical(outcome_of(reg, entry$estimate$lower, entry$estimate$upper, drift), h$outcome))
    die("the reported outcome %s does not follow from the interval; not recorded", h$outcome)
  entry$hash <- sha256_text(ledger_canonical(entry))
  dir.create(dirname(ledger), recursive = TRUE, showWarnings = FALSE)
  line <- as.character(toJSON(entry, auto_unbox = TRUE, digits = NA, null = "null"))
  if (!identical(sha256_text(ledger_canonical(fromJSON(line, simplifyVector = FALSE))), entry$hash)) die("entry does not survive a JSON round trip; not recorded")
  cat(line, "\n", file = ledger, append = TRUE, sep = "")
  if (!ledger_chain_ok(read_ledger(ledger))) die("ledger %s: chain check failed after appending", ledger)
  cat(sprintf("learn: recorded %s@%d = %s (run %s) in %s, entry %d\n", h$id, as.integer(h$version), h$outcome, manifest$run_id, ledger, entry$seq))
  quit(save = "no", status = 0)
}

if (cmd == "status") {
  out_dir <- opt("out", dirname(ledger)); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  L <- read_ledger(ledger)
  chain <- ledger_chain_ok(L)
  ids <- unique(vapply(L, function(e) e$hypothesis$id, ""))
  rows <- list(); lineages <- list()
  for (id in ids) {
    lin <- Filter(function(e) identical(e$hypothesis$id, id), L)
    vers <- sort(unique(vapply(lin, function(e) as.integer(e$hypothesis$version), 1L)))
    cur <- max(vers); cur_e <- Filter(function(e) identical(as.integer(e$hypothesis$version), cur), lin)
    reg <- cur_e[[1]]$hypothesis$region
    # every assessable run of the lineage, judged against the current version
    against <- vapply(lin, function(e) outcome_of(reg, e$estimate$lower, e$estimate$upper, e$drift), "")
    own <- vapply(cur_e, function(e) e$outcome, "")
    standing <- if (any(own == "contradicted")) "contradicted: awaiting revision" else
      if (any(own == "supported")) sprintf("supported so far (%d of %d runs)", sum(own == "supported"), length(own)) else "not yet decided"
    lineages[[id]] <- list(id = id, current = cur, region = reg, standing = standing,
                           contradicted_by = vapply(lin[against == "contradicted"], function(e) e$run_id, ""), lin = lin)
    for (e in lin) rows[[length(rows) + 1]] <- data.frame(
      hypothesis = sprintf("%s@%d", id, as.integer(e$hypothesis$version)), region = region_txt(e$hypothesis$region),
      content = sprintf("%.0f%%", 100 * content_of(e$hypothesis$region)), run = e$run_id,
      interval = sprintf("%.4f to %.4f", e$estimate$lower, e$estimate$upper), outcome = e$outcome, recorded = substr(e$recorded, 1, 10))
  }
  # theory.smt2: the ledger as definitions; per lineage, is the current version contradicted by any recorded interval?
  core <- readLines(file.path(root, "framework", "formal", "theory", "core.smt2"), warn = FALSE)
  n <- length(L); idx <- seq_len(n) - 1L
  num <- function(f) vapply(L, function(e) as.numeric(f(e)), 1)
  smt <- c(";; theory.smt2 - the state of knowledge, generated by framework/learn.R status from the knowledge ledger. Do not edit.",
           sprintf(";; ledger: %s (%d entries, hash chain %s)", ledger, n, if (chain) "intact" else "BROKEN"),
           ";; per lineage: sat = the current version is contradicted by some recorded interval (witness = that entry)",
           "(set-logic ALL)", core,
           smt_table_fun("ev_lo", idx, num(function(e) e$estimate$lower), smt_real, "0.0", value_sort = "Real"),
           smt_table_fun("ev_hi", idx, num(function(e) e$estimate$upper), smt_real, "0.0", value_sort = "Real"),
           smt_table_fun("ev_drift", idx, vapply(L, function(e) isTRUE(e$drift), TRUE), smt_bool, "false", value_sort = "Bool"))
  for (id in ids) {
    g <- lineages[[id]]; mem <- vapply(L, function(e) identical(e$hypothesis$id, id), TRUE)
    smt <- c(smt, sprintf(";; %s@%d: %s", id, g$current, region_txt(g$region)), "(push 1)", sprintf("(echo \"@obligation %s\")", id),
             smt_table_fun("ev_member", idx, mem, smt_bool, "false", value_sort = "Bool"), "(declare-const i Int)",
             sprintf("(assert (and (<= 0 i) (< i %d) (ev_member i) (not (ev_drift i)) (= (hyp_outcome_of %d %s %s (ev_lo i) (ev_hi i) false) h_contradicted)))",
                     n, KINDS[[g$region$kind]], smt_real(g$region$a), smt_real(g$region$b)),
             "(check-sat)", "(pop 1)")
  }
  smt_file <- file.path(out_dir, "theory.smt2"); writeLines(smt, smt_file)
  z <- if (length(ids)) run_z3(smt_file, "-t:60000") else list(status = 0L, lines = character())
  zr <- if (length(ids)) parse_z3_output(z$lines)$results else character()
  agree <- vapply(ids, function(id) identical(unname(zr[id]), if (length(lineages[[id]]$contradicted_by)) "sat" else "unsat"), TRUE)
  md <- c("# State of knowledge", "",
          sprintf("*Generated by `framework/learn.R status` from `%s` (%d entries; hash chain %s). Z3 %s this summary (`theory.smt2`).*",
                  ledger, n, if (chain) "intact" else "**broken**", if (all(agree)) "agrees with" else "**disagrees with**"), "",
          "Each hypothesis is a lineage of versions. A version is re-tested unchanged until the evidence calls for a",
          "revision; a revision must cite every earlier assessable run, be compatible with each of them, change the claim",
          "and stay falsifiable (`framework/formal/theory/learning.smt2`). Empirical content: the share of the plausible",
          "range of r ([-1, 1] per day) that would contradict the version.", "")
  if (!length(ids)) md <- c(md, "No hypothesis has been tested yet.")
  for (id in ids) {
    g <- lineages[[id]]
    md <- c(md, sprintf("## %s (current: version %d, %s)", id, g$current, region_txt(g$region)), "",
            sprintf("**Standing:** %s.", g$standing), "",
            sprintf("Statement: %s", Filter(function(e) identical(as.integer(e$hypothesis$version), g$current), g$lin)[[1]]$hypothesis$statement), "")
    tab <- do.call(rbind, rows)[do.call(rbind, rows)$hypothesis %in% sprintf("%s@%d", id, sort(unique(vapply(g$lin, function(e) as.integer(e$hypothesis$version), 1L)))), ]
    md <- c(md, paste("|", paste(names(tab), collapse = " | "), "|"), paste("|", paste(rep("---", ncol(tab)), collapse = " | "), "|"),
            apply(tab, 1, function(x) paste("|", paste(x, collapse = " | "), "|")), "",
            if (length(g$contradicted_by)) sprintf("Runs whose interval contradicts the current version: %s.", paste(g$contradicted_by, collapse = ", ")) else
              "No recorded interval contradicts the current version.", "")
  }
  writeLines(md, file.path(out_dir, "THEORY.md"))
  cat(sprintf("learn: %d entries, %d hypotheses; chain %s; Z3 %s; wrote %s and %s\n", n, length(ids), if (chain) "intact" else "BROKEN",
              if (all(agree)) "agrees" else "DISAGREES", file.path(out_dir, "THEORY.md"), smt_file))
  quit(save = "no", status = if (chain && all(agree)) 0 else 1)
}
die("usage: learn.R record <run_dir> [--ledger=path] | learn.R status [--ledger=path] [--out=dir]")
