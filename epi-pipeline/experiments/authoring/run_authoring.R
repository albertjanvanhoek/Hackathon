#!/usr/bin/env Rscript
# Author-time fault experiment (v0.6): apply each mutation in experiments/authoring/mutations.yaml to
#   (1) the Bend core (framework/bend/core.bend) and run the proof checker - the author-time guard;
#   (2) the R stage script and run the pipeline on every evaluation case with every guard on - the
#       run-time guards.
# PROOF.bend and LAWS.bend are never changed. Writes results_bend.csv, results_runtime.csv, results.json
# and report.md to the output folder.
#
#   Rscript experiments/authoring/run_authoring.R [--mutations=id,id] [--cases=id,id] [--jobs=2]
#                                                 [--out=experiments/authoring/results/<label>] [--label=<text>]
#                                                 [--bend-only] [--runtime-only] [--check]
# The Bend checker: `bend` on the PATH, or BEND_MAIN=<checkout>/bend2/main.ts (run with bun).
# --check (CI): the unmutated core checks, every breaks_law mutation is refused by the checker, and no
#               control run raises an alarm.
suppressPackageStartupMessages({ library(yaml); library(jsonlite); library(parallel) })
`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default) { v <- grep(paste0("^--", name, "="), args, value = TRUE); if (length(v)) sub("^--[a-z-]+=", "", v[1]) else default }
root <- normalizePath(".")
if (!file.exists(file.path(root, "architecture.yaml"))) stop("run from the epi-pipeline/ folder")
corpus <- read_yaml(file.path(root, "experiments", "authoring", "mutations.yaml"))
muts <- corpus$mutations; names(muts) <- vapply(muts, `[[`, "", "id")
sel <- opt("mutations", ""); if (nzchar(sel)) muts <- muts[strsplit(sel, ",")[[1]]]
cases <- unlist(corpus$cases); selc <- opt("cases", ""); if (nzchar(selc)) cases <- strsplit(selc, ",")[[1]]
jobs <- as.integer(opt("jobs", "2"))
label <- opt("label", format(Sys.time(), "%Y%m%d-%H%M%S"))
out_dir <- opt("out", file.path(root, "experiments", "authoring", "results", gsub("[^A-Za-z0-9_.-]+", "-", label)))
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
do_bend <- !("--runtime-only" %in% args); do_runtime <- !("--bend-only" %in% args)

# apply find/replace pairs (fixed strings); every find must occur exactly once
apply_pairs <- function(path, pairs) {
  txt <- paste(readLines(path, warn = FALSE), collapse = "\n")
  for (p in pairs) {
    n <- lengths(regmatches(txt, gregexpr(p[[1]], txt, fixed = TRUE)))
    if (n != 1) stop(sprintf("text to replace found %d times in %s: %s", n, basename(path), substr(p[[1]], 1, 60)))
    txt <- sub(p[[1]], p[[2]], txt, fixed = TRUE)
  }
  writeLines(txt, path)
}

# ---- (1) the author-time guard: the Bend proof checker -------------------------------------------------
bend_cmd <- function() {
  if (nzchar(Sys.which("bend"))) return(list(cmd = "bend", pre = character()))
  m <- Sys.getenv("BEND_MAIN"); if (nzchar(m) && file.exists(m)) return(list(cmd = "bun", pre = normalizePath(m)))
  stop("no Bend checker: put `bend` on the PATH or set BEND_MAIN=<checkout>/bend2/main.ts")
}
bend_one <- function(id) {
  m <- if (identical(id, "control")) NULL else muts[[id]]
  d <- tempfile("bend-core-"); dir.create(d)
  file.copy(list.files(file.path(root, "framework", "bend"), pattern = "\\.bend$", full.names = TRUE), d)
  err <- tryCatch({ if (!is.null(m)) apply_pairs(file.path(d, "core.bend"), m$bend$replace); "" }, error = function(e) conditionMessage(e))
  bc <- bend_cmd(); old <- setwd(d); on.exit({ setwd(old); unlink(d, recursive = TRUE) })
  t0 <- Sys.time()
  out <- suppressWarnings(system2(bc$cmd, c(bc$pre, "PROOF.bend"), stdout = TRUE, stderr = TRUE, env = "BEND_NO_TELEMETRY=1"))
  secs <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  ok <- any(grepl("ALL PROOFS CHECK", out, fixed = TRUE))
  first <- function(re) { x <- grep(re, out, value = TRUE); if (length(x)) x[1] else "" }
  loc <- sub("^Location: *", "", first("^Location:"))
  msg <- sub("^- message *: *", "", first("^- message"))
  data.frame(mutation = id, law_effect = if (is.null(m)) "control" else m$law_effect,
             accepted = ok, refused_at = if (ok) "" else loc,
             failure = if (ok) "" else if (nzchar(msg)) msg else if (nzchar(first("^- expected"))) paste("proof step does not check:", trimws(sub("^- expected *:", "expected", first("^- expected"))), "/", trimws(sub("^- observed *:", "observed", first("^- observed")))) else paste(head(out, 2), collapse = " "),
             injection_error = err, seconds = round(secs, 2), stringsAsFactors = FALSE)
}

# ---- (2) the run-time guards: the pipeline on every evaluation case, every guard on ----------------------
copy_pipeline <- function(case) {
  dst <- file.path(tempfile("epi-authoring-"), "epi-pipeline"); dir.create(dst, recursive = TRUE)
  for (p in c("run_pipeline.R", "contracts.yaml", "dictionary.yaml", "requirements.yaml", "architecture.yaml", "framework", "skills", "data"))
    file.copy(file.path(root, p), dst, recursive = TRUE)
  cd <- file.path("evals", "cases", case); dir.create(file.path(dst, cd), recursive = TRUE)
  file.copy(list.files(file.path(root, cd), full.names = TRUE), file.path(dst, cd))
  dst
}
caught_by <- function(st, out) {           # as in experiments/ablation/run_ablation.R
  m <- st$message %||% ""
  if (identical(st$status, "completed")) return("")
  if (identical(st$status, "integrity_failure")) return("integrity")
  if (grepl("violates its contract", m)) return("contract_check")
  if (grepl("^validation of", m)) return("validator")
  if (grepl("formal verification of", m)) return("z3")
  if (grepl("semantic checks of", m)) return("semantic")
  if (grepl("crashed", m)) return("crash")
  if (any(grepl("INVALID SPEC", out))) return("spec")
  "other"
}
stage_in <- function(m) { s <- regmatches(m, regexpr("'[a-z]+'", m)); if (length(s)) gsub("'", "", s) else "" }
conclusion <- function(run_dir) {          # as in experiments/ablation/run_ablation.R
  crate <- file.path(run_dir, "06_package", "crate"); base <- if (dir.exists(crate)) crate else run_dir
  r <- file.path(base, "05_report", "results.json"); e <- file.path(base, "03_model", "estimates.csv"); md <- file.path(base, "05_report", "report.md")
  if (!file.exists(r)) return(NA_character_)
  j <- fromJSON(r)
  body <- if (file.exists(md)) { x <- readLines(md, warn = FALSE); x[!grepl("run `|md5 `|Code digest|; git ", x)] } else ""
  est <- if (file.exists(e)) { d <- read.csv(e); paste(d$parameter, signif(d$estimate, 10), signif(d$lower, 10), signif(d$upper, 10), collapse = ";") } else ""
  paste(j$verdict, j$headline, est, paste(body, collapse = "\n"), sep = "\n")
}
runtime_one <- function(job) {
  m <- if (identical(job$mutation, "control")) NULL else muts[[job$mutation]]
  dst <- copy_pipeline(job$case); on.exit(unlink(dirname(dst), recursive = TRUE))
  err <- tryCatch({ if (!is.null(m)) apply_pairs(file.path(dst, m$r$file), m$r$replace); "" }, error = function(e) conditionMessage(e))
  old <- setwd(dst); on.exit(setwd(old), add = TRUE)
  t0 <- Sys.time()
  out <- suppressWarnings(system2("Rscript", c("run_pipeline.R", file.path("evals", "cases", job$case, "spec.yaml"), "--eval", "--out=runs"),
                                  stdout = TRUE, stderr = TRUE, stdin = "/dev/null", env = "EPI_DASHBOARD=0"))
  secs <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  line <- grep("^Run folder:", out, value = TRUE)
  rd <- if (length(line)) trimws(sub("^Run folder:", "", tail(line, 1))) else NA
  st <- if (!is.na(rd) && file.exists(file.path(rd, "run_status.json"))) fromJSON(file.path(rd, "run_status.json")) else
    list(status = "none", message = paste(tail(out, 3), collapse = " "))
  data.frame(mutation = job$mutation, case = job$case, law_effect = if (is.null(m)) "control" else m$law_effect,
             status = st$status, detected = !identical(st$status, "completed"), caught_by = caught_by(st, out),
             caught_stage = stage_in(st$message %||% ""), message = substr(gsub("[\r\n]+", " ", st$message %||% ""), 1, 200),
             injection_error = err, seconds = round(secs, 2),
             conclusion = if (!is.na(rd)) conclusion(rd) else NA_character_, stringsAsFactors = FALSE)
}

t_start <- Sys.time()
rb <- NULL; rr <- NULL
if (do_bend) {
  rb <- do.call(rbind, lapply(c("control", names(muts)), function(id) { r <- bend_one(id)
    cat(sprintf("bend    %-26s %s %s\n", id, if (r$accepted) "ACCEPTED" else "REFUSED ", r$refused_at)); r }))
  write.csv(rb, file.path(out_dir, "results_bend.csv"), row.names = FALSE)
}
if (do_runtime) {
  jl <- list(); for (cs in cases) for (id in c("control", names(muts))) jl[[length(jl) + 1]] <- list(case = cs, mutation = id)
  rows <- mclapply(seq_along(jl), function(i) {
    r <- tryCatch(runtime_one(jl[[i]]), error = function(e) data.frame(mutation = jl[[i]]$mutation, case = jl[[i]]$case, law_effect = NA,
      status = "runner_error", detected = NA, caught_by = "", caught_stage = "", message = conditionMessage(e), injection_error = "",
      seconds = NA, conclusion = NA, stringsAsFactors = FALSE))
    cat(sprintf("runtime [%d/%d] %-20s %-26s %-17s %s\n", i, length(jl), r$case, r$mutation, r$status, r$caught_by)); r
  }, mc.cores = jobs, mc.preschedule = FALSE)
  rr <- do.call(rbind, rows)
  ref <- rr[rr$mutation == "control", c("case", "conclusion")]; names(ref)[2] <- "ref_conclusion"
  rr <- merge(rr, ref, by = "case", all.x = TRUE, sort = FALSE)
  rr$conclusion_changed <- !is.na(rr$conclusion) & !is.na(rr$ref_conclusion) & rr$conclusion != rr$ref_conclusion
  rr$silent_harm <- rr$mutation != "control" & rr$detected %in% FALSE & rr$conclusion_changed
  rr$false_alarm <- rr$mutation == "control" & rr$detected %in% TRUE
  rr$ref_conclusion <- NULL; rr$conclusion <- NULL
  rr <- rr[order(match(rr$mutation, c("control", names(muts))), match(rr$case, cases)), ]
  write.csv(rr, file.path(out_dir, "results_runtime.csv"), row.names = FALSE)
}
bend_version <- tryCatch({ b <- bend_cmd()
  if (length(b$pre)) paste("bendlang/bend checkout", system2("git", c("-C", dirname(dirname(b$pre)), "rev-parse", "--short", "HEAD"), stdout = TRUE)[1], "run with bun", system2("bun", "--version", stdout = TRUE)[1])
  else system2("bend", "--version", stdout = TRUE, stderr = TRUE, env = "BEND_NO_TELEMETRY=1")[1] }, error = function(e) NA)
write_json(list(label = label, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1), cases = cases,
                mutations = lapply(muts, function(m) m[c("id", "description", "law_effect", "law", "counterexample")]),
                environment = list(r = R.version.string, bend = bend_version,
                                   z3 = tryCatch(system2("z3", "--version", stdout = TRUE)[1], error = function(e) NA), cores = jobs,
                                   git = tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE)[1], error = function(e) NA))),
           file.path(out_dir, "results.json"), auto_unbox = TRUE, pretty = TRUE)

# ---- report ------------------------------------------------------------------------------------------
md <- c(sprintf("# Author-time fault experiment: %s", label), "",
        sprintf("%d mutations; run-time arm on %d evaluation cases with every guard on; Bend arm on `framework/bend/`. Corpus: `experiments/authoring/mutations.yaml`.", length(muts), length(cases)), "")
if (!is.null(rb) && !is.null(rr)) {
  md <- c(md, "| mutation | law effect | Bend checker | run-time: detected | caught by | conclusion changed, undetected |", "| --- | --- | --- | --- | --- | --- |")
  for (id in c("control", names(muts))) {
    b <- rb[rb$mutation == id, ]; r <- rr[rr$mutation == id, ]
    md <- c(md, sprintf("| %s | %s | %s | %d / %d | %s | %d |", id, b$law_effect,
                        if (b$accepted) "accepted" else paste0("refused (", b$refused_at, ")"),
                        sum(r$detected, na.rm = TRUE), nrow(r), paste(unique(r$caught_by[nzchar(r$caught_by)]), collapse = ", "),
                        sum(r$silent_harm, na.rm = TRUE)))
  }
  md <- c(md, "", "## Run-time arm per case", "", "Cell: guard that stopped the run (V validator, Z Z3, S semantic, C contract, I integrity, x crash); `·` completed with the control's conclusion; **!!** completed with a different conclusion.", "",
          paste0("| mutation | ", paste(cases, collapse = " | "), " |"), paste0("|", strrep(" --- |", length(cases) + 1)))
  code <- c(validator = "V", z3 = "Z", semantic = "S", contract_check = "C", integrity = "I", crash = "x", spec = "P", other = "?")
  for (id in c("control", names(muts))) {
    cells <- vapply(cases, function(cs) { r <- rr[rr$mutation == id & rr$case == cs, ]
      if (!nrow(r)) "" else if (isTRUE(r$detected)) unname(code[r$caught_by] %||% "?") else if (isTRUE(r$silent_harm)) "**!!**" else "·" }, "")
    md <- c(md, sprintf("| %s | %s |", id, paste(cells, collapse = " | ")))
  }
  md <- c(md, "", sprintf("Bend checker: %.1f s per check on average; pipeline: %.1f s per run on average.", mean(rb$seconds), mean(rr$seconds, na.rm = TRUE)))
}
writeLines(md, file.path(out_dir, "report.md"))
cat(md, sep = "\n")

if ("--check" %in% args) {
  bad <- c(if (!is.null(rb) && !isTRUE(rb$accepted[rb$mutation == "control"])) "the unmutated Bend core does not check",
           if (!is.null(rb) && any(rb$accepted[rb$law_effect == "breaks_law"])) paste("law-breaking mutation accepted:", paste(rb$mutation[rb$law_effect == "breaks_law" & rb$accepted], collapse = ", ")),
           if (!is.null(rb) && any(nzchar(rb$injection_error))) paste("Bend injection errors:", paste(rb$mutation[nzchar(rb$injection_error)], collapse = ", ")),
           if (!is.null(rr) && any(rr$false_alarm, na.rm = TRUE)) "false alarm on a control run",
           if (!is.null(rr) && any(nzchar(rr$injection_error))) paste("R injection errors:", paste(unique(rr$mutation[nzchar(rr$injection_error)]), collapse = ", ")))
  if (length(bad)) { cat("AUTHORING CHECK FAILED\n", paste0(" - ", bad, "\n"), sep = ""); quit(save = "no", status = 1) }
  cat("Authoring check passed.\n")
}
