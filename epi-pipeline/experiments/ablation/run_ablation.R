#!/usr/bin/env Rscript
# Ablation experiment: switch guard components off (architecture.yaml: toggle), inject faults from
# experiments/ablation/faults.yaml, and record what is caught, where, by which component, at what cost.
#
#   Rscript experiments/ablation/run_ablation.R [--design=loo|single|full|factorial] [--faults=id,id]
#                                               [--reps=1] [--jobs=2] [--out=experiments/ablation/results/<label>]
#                                               [--label=<text>] [--keep] [--check] [--dashboards]
# --dashboards keeps the live run dashboard on (off by default so it does not enter the timings);
# with --keep each run's dashboard.html stays in its temporary copy.
#
# Designs (configurations = sets of disabled components):
#   loo        all on; each component off in turn (leave one out); all off            (7 configurations)
#   single     all off; each component alone on                                        (6)
#   full       loo + single                                                            (12)
#   factorial  every subset of the 5 switchable components                             (32)
# Every configuration also runs the control (no fault) to measure false alarms, time and the reference
# conclusion. Each run happens in its own disposable copy of the pipeline (like tests/run_adversarial.R).
# Writes results.csv (one row per run), results.json (design, configurations, faults, environment) and
# report.md (detection matrix, detection by class, unique catches, silent harm, cost).
suppressPackageStartupMessages({ library(yaml); library(jsonlite); library(parallel) })
`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default) { v <- grep(paste0("^--", name, "="), args, value = TRUE); if (length(v)) sub("^--[a-z]+=", "", v[1]) else default }
root <- normalizePath(".")
if (!file.exists(file.path(root, "architecture.yaml"))) stop("run from the epi-pipeline/ folder")
source(file.path(root, "framework", "lib.R"))                     # COMPONENT_TOGGLES
TOGGLES <- COMPONENT_TOGGLES
design <- opt("design", "loo"); reps <- as.integer(opt("reps", "1")); jobs <- as.integer(opt("jobs", "2"))
label <- opt("label", format(Sys.time(), "%Y%m%d-%H%M%S"))
out_dir <- opt("out", file.path(root, "experiments", "ablation", "results", gsub("[^A-Za-z0-9_.-]+", "-", label)))
keep <- "--keep" %in% args
corpus <- read_yaml(file.path(root, "experiments", "ablation", "faults.yaml"))
faults <- corpus$faults
names(faults) <- vapply(faults, `[[`, "", "id")
sel <- opt("faults", "")
if (nzchar(sel)) { ids <- strsplit(sel, ",")[[1]]; if (length(setdiff(ids, names(faults)))) stop("unknown faults: ", paste(setdiff(ids, names(faults)), collapse = ", ")); faults <- faults[ids] }
contracts <- read_yaml(file.path(root, "contracts.yaml"))
STAGES <- vapply(contracts$stages, `[[`, "", "name")
skill_of <- setNames(vapply(contracts$stages, `[[`, "", "skill"), STAGES)

# ---- configurations -------------------------------------------------------------------------------
cfg <- function(name, disabled) list(name = name, disabled = sort(disabled))
configs <- switch(design,
  loo = c(list(cfg("all_on", character())), lapply(TOGGLES, function(t) cfg(paste0("no_", t), t)), list(cfg("all_off", TOGGLES))),
  single = c(list(cfg("all_off", TOGGLES)), lapply(TOGGLES, function(t) cfg(paste0("only_", t), setdiff(TOGGLES, t)))),
  full = c(list(cfg("all_on", character())), lapply(TOGGLES, function(t) cfg(paste0("no_", t), t)), list(cfg("all_off", TOGGLES)),
           lapply(TOGGLES, function(t) cfg(paste0("only_", t), setdiff(TOGGLES, t)))),
  factorial = lapply(0:(2^length(TOGGLES) - 1), function(i) { on <- bitwAnd(i, 2^(seq_along(TOGGLES) - 1)) > 0
    cfg(if (all(on)) "all_on" else if (!any(on)) "all_off" else paste0("on_", paste(TOGGLES[on], collapse = "+")), TOGGLES[!on]) }),
  stop("unknown design: ", design))

# ---- one run ---------------------------------------------------------------------------------------
copy_pipeline <- function() {
  # with --keep the copies go into the result folder (R's own temp folder is deleted when R exits)
  base <- if (keep) file.path(out_dir, "runs") else tempdir()
  dir.create(base, showWarnings = FALSE, recursive = TRUE)
  dst <- file.path(tempfile("epi-ablation-", tmpdir = base), "epi-pipeline"); dir.create(dst, recursive = TRUE)
  for (p in c("run_pipeline.R", "contracts.yaml", "dictionary.yaml", "requirements.yaml", "architecture.yaml", "framework", "skills", "data"))
    file.copy(file.path(root, p), dst, recursive = TRUE)
  case <- dirname(corpus$base_spec)
  dir.create(file.path(dst, case), recursive = TRUE); file.copy(list.files(file.path(root, case), full.names = TRUE), file.path(dst, case))
  dst
}
append_code <- function(script, code) cat("\n", paste(code, collapse = "\n"), "\n", file = script, append = TRUE, sep = "")
apply_fault <- function(f, dst) {
  if (is.null(f)) return(invisible())
  if (length(f$spec)) { p <- file.path(dst, corpus$base_spec); s <- read_yaml(p); eval(parse(text = paste(f$spec, collapse = "\n"))); write_yaml(s, p) }
  if (length(f$script)) {
    script <- file.path(dst, skill_of[[f$script]], "scripts", "run.R")
    if (length(f$replace)) { src <- readLines(script); if (!any(grepl(f$replace[1], src, fixed = TRUE))) stop("fault ", f$id, ": text to replace not found")
      writeLines(sub(f$replace[1], f$replace[2], src, fixed = TRUE), script) }
    if (length(f$code)) append_code(script, f$code)
  }
  if (length(f$crate)) append_code(file.path(dst, skill_of[["package"]], "scripts", "run.R"), c(
    'm <- jsonlite::fromJSON(file.path(crate, "ro-crate-metadata.json"), simplifyVector = FALSE)',
    'byid <- function(i) which(vapply(m[["@graph"]], function(e) e[["@id"]], "") == i)', f$crate,
    'jsonlite::write_json(m, file.path(crate, "ro-crate-metadata.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)'))
}
# which guard stopped the run (run_status.json message), in harness vocabulary
caught_by <- function(st, out) {
  m <- st$message %||% ""
  if (identical(st$status, "completed")) return("")
  if (identical(st$status, "integrity_failure")) return("integrity")
  if (grepl("violates its contract", m)) return("contract_check")
  if (grepl("^validation of", m)) return("validator")
  if (grepl("formal verification of", m)) return("z3")
  if (grepl("semantic checks of", m)) return("semantic")
  if (grepl("crashed", m)) return("crash")
  if (any(grepl("INVALID SPEC \\(formal preflight", out))) return("z3")
  if (any(grepl("INVALID SPEC", out))) return("spec_schema")
  "other"
}
stage_in <- function(m) { s <- regmatches(m, regexpr("'[a-z]+'", m)); if (length(s)) gsub("'", "", s) else "" }
# the published conclusion: what a reader of the crate takes away (verdict, headline, estimates, key finding)
conclusion <- function(run_dir) {
  crate <- file.path(run_dir, "06_package", "crate")
  base <- if (dir.exists(crate)) crate else run_dir
  r <- file.path(base, "05_report", "results.json"); e <- file.path(base, "03_model", "estimates.csv"); md <- file.path(base, "05_report", "report.md")
  if (!file.exists(r)) return(NA_character_)
  j <- fromJSON(r)
  # the whole report, minus the lines that differ between any two runs (run id, hashes, code digest, commit)
  body <- if (file.exists(md)) { x <- readLines(md, warn = FALSE); x[!grepl("run `|md5 `|Code digest|; git ", x)] } else ""
  est <- if (file.exists(e)) { d <- read.csv(e); paste(d$parameter, signif(d$estimate, 10), signif(d$lower, 10), signif(d$upper, 10), collapse = ";") } else ""
  paste(j$verdict, j$headline, est, paste(body, collapse = "\n"), sep = "\n")
}
run_one <- function(job) {
  dst <- copy_pipeline(); on.exit(if (!keep) unlink(dirname(dst), recursive = TRUE))
  f <- if (identical(job$fault, "control")) NULL else faults[[job$fault]]
  # a fault that targets a component's output (e.g. a Z3 action) cannot be injected when that component is off
  if (!is.null(f) && length(f$requires) && any(unlist(f$requires) %in% job$disabled))
    return(data.frame(config = job$config, disabled = paste(job$disabled, collapse = "+"), rep = job$rep, fault = job$fault,
                      class = f$class, fault_stage = f$stage, touches_conclusion = isTRUE(f$touches_conclusion), status = "not_applicable",
                      detected = NA, caught_by = "", caught_stage = "", message = paste("requires", paste(unlist(f$requires), collapse = "+")),
                      injection_error = "", seconds = NA, secs_stage = NA, secs_validator = NA, secs_z3 = NA, secs_semantic = NA,
                      conclusion = NA_character_, stringsAsFactors = FALSE))
  err <- tryCatch({ apply_fault(f, dst); "" }, error = function(e) conditionMessage(e))
  old <- setwd(dst); on.exit(setwd(old), add = TRUE)
  t0 <- Sys.time()
  out <- suppressWarnings(system2("Rscript", c("run_pipeline.R", corpus$base_spec, "--eval", "--out=runs",
                                               if (length(job$disabled)) paste0("--disable=", paste(job$disabled, collapse = ","))),
                                  stdout = TRUE, stderr = TRUE, stdin = "/dev/null",
                                  env = if ("--dashboards" %in% args) character() else "EPI_DASHBOARD=0"))   # rendering off: clean timing
  secs <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  line <- grep("^Run folder:", out, value = TRUE)
  rd <- if (length(line)) trimws(sub("^Run folder:", "", tail(line, 1))) else NA
  st <- if (!is.na(rd) && file.exists(file.path(rd, "run_status.json"))) fromJSON(file.path(rd, "run_status.json")) else
    list(status = if (any(grepl("INVALID SPEC", out))) "invalid_spec" else "none", message = paste(tail(out, 3), collapse = " "))
  ev <- if (!is.na(rd) && file.exists(file.path(rd, "log.jsonl"))) lapply(readLines(file.path(rd, "log.jsonl")), fromJSON) else list()
  tsum <- function(kind) sum(vapply(Filter(function(e) identical(e$event, kind), ev), function(e) as.numeric(e$seconds %||% 0), 0))
  data.frame(config = job$config, disabled = paste(job$disabled, collapse = "+"), rep = job$rep, fault = job$fault,
             class = if (is.null(f)) "control" else f$class, fault_stage = if (is.null(f)) "" else f$stage,
             touches_conclusion = if (is.null(f)) NA else isTRUE(f$touches_conclusion),
             status = st$status, detected = !identical(st$status, "completed"), caught_by = caught_by(st, out),
             caught_stage = stage_in(st$message %||% ""), message = substr(gsub("[\r\n]+", " ", st$message %||% ""), 1, 200),
             injection_error = err, seconds = round(secs, 2), secs_stage = tsum("stage_run"), secs_validator = tsum("stage_validate"),
             secs_z3 = tsum("stage_formal"), secs_semantic = tsum("stage_semantic"),
             conclusion = if (!is.na(rd)) conclusion(rd) else NA_character_, stringsAsFactors = FALSE)
}

jobs_list <- list()
for (c0 in configs) for (r in seq_len(reps)) for (fid in c("control", names(faults)))
  jobs_list[[length(jobs_list) + 1]] <- list(config = c0$name, disabled = c0$disabled, rep = r, fault = fid)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
cat(sprintf("ablation: design %s, %d configurations x %d faults (+ control) x %d reps = %d runs, %d jobs -> %s\n",
            design, length(configs), length(faults), reps, length(jobs_list), jobs, out_dir))
t_start <- Sys.time()
rows <- mclapply(seq_along(jobs_list), function(i) {
  r <- tryCatch(run_one(jobs_list[[i]]), error = function(e) { j <- jobs_list[[i]]
    data.frame(config = j$config, disabled = paste(j$disabled, collapse = "+"), rep = j$rep, fault = j$fault, class = NA, fault_stage = NA,
               touches_conclusion = NA, status = "runner_error", detected = NA, caught_by = "", caught_stage = "", message = conditionMessage(e),
               injection_error = "", seconds = NA, secs_stage = NA, secs_validator = NA, secs_z3 = NA, secs_semantic = NA, conclusion = NA) })
  cat(sprintf("[%d/%d] %-22s %-26s %-17s %s\n", i, length(jobs_list), r$config, r$fault, r$status, r$caught_by))
  r
}, mc.cores = jobs, mc.preschedule = FALSE)
res <- do.call(rbind, rows)

# silent harm: an undetected fault whose published conclusion differs from the control run of the same configuration and rep
ref <- res[res$fault == "control", c("config", "rep", "conclusion")]; names(ref)[3] <- "ref_conclusion"
res <- merge(res, ref, by = c("config", "rep"), all.x = TRUE, sort = FALSE)
res$conclusion_changed <- !is.na(res$conclusion) & !is.na(res$ref_conclusion) & res$conclusion != res$ref_conclusion
res$silent_harm <- res$fault != "control" & res$detected %in% FALSE & res$conclusion_changed
res$false_alarm <- res$fault == "control" & res$detected %in% TRUE
res$conclusion_md5 <- ifelse(is.na(res$conclusion), "", vapply(res$conclusion, function(x) if (is.na(x)) "" else
  { tf <- tempfile(); writeLines(x, tf); h <- unname(tools::md5sum(tf)); unlink(tf); h }, ""))
res$ref_conclusion <- NULL; res$conclusion <- NULL
res <- res[order(match(res$config, vapply(configs, `[[`, "", "name")), res$rep, match(res$fault, c("control", names(faults)))), ]
write.csv(res, file.path(out_dir, "results.csv"), row.names = FALSE)
write_json(list(label = label, design = design, reps = reps, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                minutes = round(as.numeric(difftime(Sys.time(), t_start, units = "mins")), 1),
                configurations = configs, faults = lapply(faults, function(f) f[c("id", "class", "stage", "origin", "description", "touches_conclusion")]),
                base_spec = corpus$base_spec, toggles = TOGGLES,
                environment = list(r = R.version.string, z3 = tryCatch(system2("z3", "--version", stdout = TRUE)[1], error = function(e) NA),
                                   python = tryCatch(system2("python3", "--version", stdout = TRUE)[1], error = function(e) NA),
                                   cores = jobs, git = tryCatch(system2("git", c("rev-parse", "HEAD"), stdout = TRUE)[1], error = function(e) NA))),
           file.path(out_dir, "results.json"), auto_unbox = TRUE, pretty = TRUE)
system2("Rscript", c(file.path(root, "experiments", "ablation", "report_ablation.R"), shQuote(out_dir)))

# --check (CI): the experiment itself must be sound - no false alarms, no injection or runner errors,
# and with every component on every fault is stopped
if ("--check" %in% args) {
  bad <- c(if (any(res$false_alarm, na.rm = TRUE)) paste("false alarms in:", paste(res$config[res$false_alarm %in% TRUE], collapse = ", ")),
           if (any(nzchar(res$injection_error))) paste("injection errors:", paste(unique(res$fault[nzchar(res$injection_error)]), collapse = ", ")),
           if (any(res$status %in% c("runner_error", "none"))) "runner errors",
           if ("all_on" %in% res$config && any(!res$detected[res$config == "all_on" & res$fault != "control"]))
             paste("missed with every component on:", paste(res$fault[res$config == "all_on" & res$fault != "control" & !res$detected], collapse = ", ")))
  if (length(bad)) { cat("ABLATION CHECK FAILED\n", paste0(" - ", bad, "\n"), sep = ""); quit(save = "no", status = 1) }
  cat("Ablation check passed.\n")
}
