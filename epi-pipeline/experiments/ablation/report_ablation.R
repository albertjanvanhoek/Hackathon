#!/usr/bin/env Rscript
# Renders report.md for one ablation result folder (results.csv + results.json).
#   Rscript experiments/ablation/report_ablation.R <result_dir>
suppressPackageStartupMessages({ library(jsonlite) })
d <- commandArgs(trailingOnly = TRUE)[1]
res <- read.csv(file.path(d, "results.csv"), stringsAsFactors = FALSE, colClasses = c(caught_by = "character", caught_stage = "character", injection_error = "character", disabled = "character"), na.strings = "NA")
for (k in c("caught_by", "caught_stage", "injection_error", "disabled")) res[[k]][is.na(res[[k]])] <- ""
meta <- fromJSON(file.path(d, "results.json"), simplifyVector = FALSE)
cfgs <- vapply(meta$configurations, `[[`, "", "name")
fids <- unique(res$fault[res$fault != "control"])
pct <- function(x) if (length(x) && !all(is.na(x))) sprintf("%.0f%%", 100 * mean(x, na.rm = TRUE)) else "–"
mdt <- function(df) c(paste("|", paste(names(df), collapse = " | "), "|"), paste("|", paste(rep("---", ncol(df)), collapse = " | "), "|"),
                      apply(df, 1, function(r) paste("|", paste(r, collapse = " | "), "|")))
ABBR <- c(contract_check = "C", validator = "V", z3 = "Z", semantic = "S", integrity = "I", crash = "x", spec_schema = "P", other = "?")
faults <- res[res$fault != "control", ]
ctrl <- res[res$fault == "control", ]

# 1. detection matrix
cell <- function(f, c0) {
  r <- faults[faults$fault == f & faults$config == c0, ]
  if (!nrow(r)) return("")
  paste(vapply(seq_len(nrow(r)), function(i) {
    if (identical(r$status[i], "not_applicable")) "n/a" else if (is.na(r$detected[i])) "err" else if (r$detected[i]) paste0(ABBR[[r$caught_by[i]]] %||% "?", if (nzchar(r$caught_stage[i]) && r$caught_stage[i] != r$fault_stage[i]) "+" else "")
    else if (isTRUE(r$silent_harm[i])) "**!!**" else "·" }, ""), collapse = "/")
}
`%||%` <- function(a, b) if (is.null(a)) b else a
cls <- setNames(faults$class[match(fids, faults$fault)], fids)
mat <- data.frame(fault = fids, class = cls[fids], stage = faults$fault_stage[match(fids, faults$fault)], check.names = FALSE)
for (c0 in cfgs) mat[[c0]] <- vapply(fids, cell, "", c0 = c0)
mat <- mat[order(mat$class, mat$stage), ]

# 2. per configuration
per_cfg <- do.call(rbind, lapply(cfgs, function(c0) {
  f <- faults[faults$config == c0 & faults$status != "not_applicable", ]; k <- ctrl[ctrl$config == c0, ]
  data.frame(configuration = c0, disabled = if (nzchar(f$disabled[1] %||% "")) f$disabled[1] else "–",
             detected = sprintf("%d / %d", sum(f$detected, na.rm = TRUE), nrow(f)), rate = pct(f$detected),
             `undetected, conclusion changed` = sum(f$silent_harm, na.rm = TRUE),
             `caught late (later stage)` = sum(f$detected & nzchar(f$caught_stage) & f$caught_stage != f$fault_stage, na.rm = TRUE),
             `false alarms (control)` = sum(k$false_alarm, na.rm = TRUE),
             `control run (s)` = sprintf("%.1f", mean(k$seconds, na.rm = TRUE)), check.names = FALSE)
}))

# 3. detection rate by class
classes <- sort(unique(faults$class))
by_class <- data.frame(class = classes, n = vapply(classes, function(x) length(unique(faults$fault[faults$class == x])), 0L))
for (c0 in cfgs) by_class[[c0]] <- vapply(classes, function(x) pct(faults$detected[faults$class == x & faults$config == c0 & faults$status != "not_applicable"]), "")

# 4. what each component adds: lost when removed from all-on (necessary given the others); caught alone (sufficient)
det <- function(c0, f) { r <- faults$detected[faults$config == c0 & faults$fault == f & faults$status != "not_applicable"]; if (length(r)) mean(r) == 1 else NA }
tog <- unlist(meta$toggles)
unique_rows <- lapply(tog, function(t) {
  lost <- if (all(c("all_on", paste0("no_", t)) %in% cfgs)) fids[vapply(fids, function(f) isTRUE(det("all_on", f)) && isFALSE(det(paste0("no_", t), f)), TRUE)] else NA
  alone <- if (paste0("only_", t) %in% cfgs) fids[vapply(fids, function(f) isTRUE(det(paste0("only_", t), f)), TRUE)] else NA
  first <- if ("all_on" %in% cfgs) fids[vapply(fids, function(f) any(faults$config == "all_on" & faults$fault == f & faults$caught_by == t), TRUE)] else NA
  data.frame(component = t,
             `first to catch (all on)` = if (identical(first, NA)) "–" else length(first),
             `lost when removed` = if (identical(lost, NA)) "–" else if (length(lost)) paste(lost, collapse = ", ") else "none",
             `caught when alone` = if (identical(alone, NA)) "–" else length(alone),
             `mean s per run (all on)` = { k <- ctrl[ctrl$config == "all_on", ]
               col <- c(validator = "secs_validator", z3 = "secs_z3", semantic = "secs_semantic")[t]
               if (!is.na(col) && nrow(k)) sprintf("%.1f", mean(k[[col]], na.rm = TRUE)) else "≈0" }, check.names = FALSE)
})
uniq <- do.call(rbind, unique_rows)

md <- c(sprintf("# Ablation results: %s", meta$label), "",
  sprintf("Design `%s`, %d configurations × %d faults (+ control) × %d rep(s); %s min on %s core(s). Base case `%s`. Git `%s`.",
          meta$design, length(cfgs), length(fids), meta$reps, meta$minutes, meta$environment$cores, meta$base_spec, meta$environment$git %||% "?"),
  "", "Generated by `experiments/ablation/report_ablation.R`; raw data in `results.csv`. Protocol: `experiments/ablation/PROTOCOL.md`.", "",
  "## Per configuration", "", mdt(per_cfg), "",
  "## Detection by fault class", "", mdt(by_class), "",
  "## What each component adds", "",
  "*First to catch*: faults this component stops first when everything is on. *Lost when removed*: faults caught with everything on but missed when only this component is off (no other guard backs it up). *Caught when alone*: faults it stops with every other guard off.", "",
  mdt(uniq), "",
  "## Detection matrix", "",
  "Cell: the guard that stopped the run — C contract check, V validator, Z Z3, S semantic (OWL/SHACL), I integrity, x the stage crashed, P spec schema; `+` caught at a later stage than the fault; `n/a` fault not applicable (it targets the output of a disabled component); `·` undetected; **!!** undetected *and* the published conclusion differs from the control run.", "",
  mdt(mat), "")
writeLines(md, file.path(d, "report.md"))
cat("wrote", file.path(d, "report.md"), "\n")
