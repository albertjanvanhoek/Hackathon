# Read-only views on the pipeline's files, background jobs and review notes.
# Everything the dashboard shows comes from the run folders, evals/ and feedback/notes/;
# the dashboard never writes to a run folder, the framework or the evaluation truth.

suppressPackageStartupMessages({ library(jsonlite); library(yaml) })
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a

RSCRIPT <- normalizePath(file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"), winslash = "/")

rp <- function(...) file.path(ROOT, ...)
read_json_safe <- function(p, simplify = FALSE) if (file.exists(p)) tryCatch(fromJSON(p, simplifyVector = simplify), error = function(e) NULL) else NULL
read_csv_safe <- function(p, ...) if (file.exists(p)) tryCatch(read.csv(p, check.names = FALSE, ...), error = function(e) NULL) else NULL
read_text <- function(p) if (file.exists(p)) paste(readLines(p, warn = FALSE, encoding = "UTF-8"), collapse = "\n") else ""
mtime <- function(p) { m <- file.mtime(p); m[is.na(m)] <- 0; as.numeric(m) }

CONTRACTS <- read_yaml(rp("contracts.yaml"))
STAGES <- vapply(CONTRACTS$stages, `[[`, "", "name")
STAGE_DIR <- setNames(vapply(CONTRACTS$stages, `[[`, "", "dir"), STAGES)
STAGE_SKILL <- setNames(vapply(CONTRACTS$stages, `[[`, "", "skill"), STAGES)

# ---- runs -------------------------------------------------------------------------------
RUN_ROOTS <- c(outputs = "outputs", evals = "evals/runs")

all_run_dirs <- function(include_evals = TRUE) {
  roots <- if (include_evals) RUN_ROOTS else RUN_ROOTS["outputs"]
  d <- unlist(lapply(roots, function(r) list.dirs(rp(r), recursive = FALSE)), use.names = FALSE)
  d[file.exists(file.path(d, "manifest.json"))]
}
# runs made with the current contracts version (older runs have other stages)
run_version <- function(d) read_json_safe(file.path(d, "manifest.json"))$contracts_version %||% "?"
run_dirs <- function(include_evals = TRUE) {
  d <- all_run_dirs(include_evals)
  d[vapply(d, run_version, "") == CONTRACTS$version]
}
older_runs <- function() sum(vapply(all_run_dirs(TRUE), run_version, "") != CONTRACTS$version)

runs_signature <- function(include_evals = TRUE) {
  d <- run_dirs(include_evals)
  paste(basename(d), mtime(file.path(d, "log.jsonl")), mtime(file.path(d, "run_status.json")),
        lengths(lapply(file.path(d, "approvals"), list.files)), collapse = "|")
}

read_events <- function(dir) {
  p <- file.path(dir, "log.jsonl")
  if (!file.exists(p)) return(list())
  lapply(readLines(p, warn = FALSE), function(l) tryCatch(fromJSON(l, simplifyVector = FALSE), error = function(e) NULL))
}

# status of a run, including "running" (the harness has not written run_end yet)
run_state <- function(dir, events = read_events(dir)) {
  last <- if (length(events)) events[[length(events)]] else NULL
  st <- read_json_safe(file.path(dir, "run_status.json"))
  if (!is.null(last) && identical(last$event, "run_end")) return(st$status %||% last$status %||% "unknown")
  age <- as.numeric(Sys.time()) - mtime(file.path(dir, "log.jsonl"))
  if (age < 30 * 60) "running" else "interrupted"
}

run_summary <- function(dir) {
  m <- read_json_safe(file.path(dir, "manifest.json"))
  ev <- read_events(dir)
  res <- read_json_safe(file.path(dir, "05_report", "results.json"))
  done <- STAGES[file.exists(file.path(dir, "stages", paste0(STAGES, ".json")))]
  list(id = basename(dir), dir = dir, root = basename(dirname(dir)) ,
       evaluation = identical(m$mode, "evaluation"), created = m$created %||% "",
       spec_source = m$spec_source %||% "", raw_source = m$raw_source %||% "",
       status = run_state(dir, ev), n_done = length(done), verdict = res$verdict %||% "",
       hypothesis = if (isTRUE(res$hypothesis$present)) res$hypothesis$outcome else "")
}

list_runs <- function(include_evals = TRUE) {
  d <- run_dirs(include_evals)
  if (!length(d)) return(list())
  s <- lapply(d, run_summary)
  s[order(vapply(s, `[[`, "", "created"), decreasing = TRUE)]
}

# the guard steps of every stage, in harness order (event names in log.jsonl)
STEPS <- c(run = "stage_run", contract = "stage_contract", validator = "stage_validate", z3 = "stage_formal", semantic = "stage_semantic")
STEP_LABEL <- c(run = "script", contract = "contract", validator = "validator", z3 = "Z3", semantic = "OWL/SHACL")
STEP_COMPONENT <- c(run = NA, contract = "contract_check", validator = "validator", z3 = "z3", semantic = "semantic")

# per-stage state for the progress tracker, with the state of each guard step
stage_states <- function(dir) {
  ev <- read_events(dir)
  status <- run_state(dir, ev)
  sp <- read_yaml(file.path(dir, "input", "spec.yaml"))
  m <- read_json_safe(file.path(dir, "manifest.json"))
  comp <- m$components %||% list()
  checkpoints <- if (identical(m$mode, "evaluation")) character() else unlist(sp$checkpoints)
  runs <- Filter(function(e) identical(e$event, "stage_run"), ev)
  vals <- Filter(function(e) identical(e$event, "stage_validate"), ev)
  first_open <- TRUE
  lapply(STAGES, function(s) {
    validated <- file.exists(file.path(dir, "stages", paste0(s, ".json")))
    r <- Filter(function(e) identical(e$stage, s), runs); v <- Filter(function(e) identical(e$stage, s), vals)
    sev <- Filter(function(e) identical(e$stage, s), ev)
    started <- vapply(Filter(function(e) identical(e$event, "step_start"), sev), function(e) e$step %||% "", "")
    steps <- vapply(names(STEPS), function(k) {
      if (!is.na(STEP_COMPONENT[[k]]) && identical(comp[[STEP_COMPONENT[[k]]]], FALSE)) return("off")
      if (k == "semantic" && !length(stage_of_contract(s)$semantic)) return("n/a")
      e <- Filter(function(x) identical(x$event, STEPS[[k]]), sev)
      if (length(e)) { e <- e[[length(e)]]
        return(if (length(unlist(e$problems)) || (!is.null(e$exit_code) && e$exit_code != 0)) "failed" else "passed") }
      if (k %in% started || (k == "run" && "run" %in% started)) "running" else "pending"
    }, "")
    secs <- sum(vapply(sev, function(e) if (e$event %in% STEPS) as.numeric(e$seconds %||% 0) else 0, 0))
    state <- if (validated) {
      if (s %in% checkpoints) {
        if (file.exists(file.path(dir, "approvals", paste0(s, ".json")))) "approved"
        else if (status == "paused") "awaiting approval" else "passed"
      } else "passed"
    } else if (first_open) {
      first_open <<- FALSE
      if (status == "running") "running"
      else if (status %in% c("failed", "integrity_failure") && length(r)) "failed"
      else if (status == "interrupted" && length(r)) "interrupted"
      else "pending"
    } else "pending"
    probs <- unlist(lapply(Filter(function(e) e$event %in% STEPS, sev), function(e) unlist(e$problems)))
    list(stage = s, dir = STAGE_DIR[[s]], state = state, seconds = secs, checkpoint = s %in% checkpoints,
         steps = steps, problems = probs)
  })
}

stage_of_contract <- function(s) CONTRACTS$stages[[match(s, STAGES)]]
validation <- function(dir, stage) read_json_safe(file.path(dir, STAGE_DIR[[stage]], "validation.json"))
formal_result <- function(dir, set) read_json_safe(file.path(dir, "formal", paste0(set, ".json")))
semantic_result <- function(dir, set) read_json_safe(file.path(dir, "semantic", paste0(set, ".json")))
# formal sets checked before any stage (spec preflight, hypothesis against the ledger)
PRE_SETS <- c(spec = "Spec preflight", learning = "Hypothesis vs. knowledge ledger")

ledger_entries <- function() {
  p <- rp("knowledge", "ledger.jsonl")
  if (!file.exists(p)) return(list())
  Filter(Negate(is.null), lapply(readLines(p, warn = FALSE), function(l) tryCatch(fromJSON(l, simplifyVector = FALSE), error = function(e) NULL)))
}

# URL prefix for files of a run (registered with shiny::addResourcePath)
run_url <- function(dir) paste0(if (basename(dirname(dir)) == "runs") "evalruns" else "outputs", "/", basename(dir))

report_html <- function(dir) {
  p <- file.path(dir, "05_report", "report.md")
  if (!file.exists(p)) return(NULL)
  md <- read_text(p)
  md <- gsub("](../", paste0("](", run_url(dir), "/"), md, fixed = TRUE)
  commonmark::markdown_html(md, extensions = TRUE)
}
md_html <- function(text) commonmark::markdown_html(text, extensions = TRUE)

# ---- git ------------------------------------------------------------------------------------
git <- function(...) {
  a <- c("-C", ROOT, ...)
  a <- ifelse(grepl("[ %]", a), shQuote(a, type = if (.Platform$OS.type == "windows") "cmd" else "sh"), a)
  out <- tryCatch(suppressWarnings(system2("git", a, stdout = TRUE, stderr = TRUE)),
                  error = function(e) character())
  paste(out, collapse = "\n")
}
git_head <- function() git("log", "-1", "--format=%h %s")
git_branch <- function() git("rev-parse", "--abbrev-ref", "HEAD")
git_base <- function() {
  for (b in c("main", "origin/main", "master")) if (nzchar(git("rev-parse", "--verify", "--quiet", b))) return(b)
  "HEAD"
}

# ---- background jobs (pipeline runs, evals, probes, lint) ----------------------------------
JOB_DIR <- rp("dashboard", ".jobs")
dir.create(JOB_DIR, showWarnings = FALSE, recursive = TRUE)
JOBS <- new.env()

start_job <- function(kind, args, label = kind) {
  id <- paste0(format(Sys.time(), "%Y%m%d-%H%M%S"), "-", kind)
  log <- file.path(JOB_DIR, paste0(id, ".log"))
  writeLines(sprintf("$ Rscript %s", paste(args, collapse = " ")), log)
  p <- processx::process$new(RSCRIPT, args, wd = ROOT, stdout = paste0(log, ".out"), stderr = "2>&1",
                             cleanup = FALSE)
  JOBS[[id]] <- list(id = id, kind = kind, label = label, process = p, log = log, started = Sys.time())
  id
}

job_info <- function(id) {
  j <- JOBS[[id]]; if (is.null(j)) return(NULL)
  alive <- j$process$is_alive()
  out <- c(readLines(j$log, warn = FALSE),
           if (file.exists(paste0(j$log, ".out"))) readLines(paste0(j$log, ".out"), warn = FALSE))
  list(id = id, kind = j$kind, label = j$label, alive = alive,
       exit = if (alive) NA else j$process$get_exit_status(), output = out,
       secs = round(as.numeric(difftime(Sys.time(), j$started, units = "secs"))))
}
jobs_of <- function(kind) {
  ids <- ls(JOBS); ids <- ids[vapply(ids, function(i) JOBS[[i]]$kind %in% kind, TRUE)]
  sort(ids, decreasing = TRUE)
}
any_alive <- function(kind) any(vapply(jobs_of(kind), function(i) JOBS[[i]]$process$is_alive(), TRUE))

# ---- data and specs ------------------------------------------------------------------------
data_files <- function() sort(list.files(rp("data", "raw"), pattern = "\\.(csv|CSV)$"))
spec_files <- function() sort(list.files(rp("specs"), pattern = "\\.ya?ml$"))

source(rp("framework", "lib.R"), local = (LIB <- new.env()))
check_spec_text <- function(text) {
  spec <- tryCatch(yaml.load(text), error = function(e) e)
  if (inherits(spec, "error")) return(list(ok = FALSE, errors = paste("YAML error:", conditionMessage(spec))))
  errs <- LIB$check_spec(spec, CONTRACTS)
  raw <- spec$data$raw_path
  if (is.character(raw) && length(raw) == 1) {
    if (!file.exists(rp(raw))) errs <- c(errs, sprintf("data.raw_path: %s not found", raw))
    else {
      hdr <- names(read.csv(rp(raw), nrows = 1, check.names = FALSE))
      miss <- setdiff(unlist(spec$data$columns), hdr)
      if (length(miss)) errs <- c(errs, sprintf("data.columns: not in the raw file header: %s (header: %s)",
                                                paste(miss, collapse = ", "), paste(hdr, collapse = ", ")))
    }
  }
  list(ok = !length(errs), errors = errs, spec = spec)
}

# a first draft from the example spec, with the column mapping guessed from the header
draft_spec <- function(data_file) {
  ex <- read_yaml(rp("specs", "example_outbreak.yaml"))
  id <- gsub("[^A-Za-z0-9_-]", "_", tools::file_path_sans_ext(data_file))
  ex$analysis$id <- id
  ex$analysis$analyst <- "to be filled in"
  ex$data$raw_path <- file.path("data", "raw", data_file)
  ex$data$cutoff_date <- format(Sys.Date())
  hdr <- names(read.csv(rp("data", "raw", data_file), nrows = 1, check.names = FALSE))
  guesses <- list(case_id = c("case_id", "id", "caseid", "case"), date_onset = c("date_onset", "onset", "onset_date", "symptom_onset"),
                  date_report = c("date_report", "reported", "report_date", "date_reported", "notification_date"),
                  sex = c("sex", "gender"), age_years = c("age_years", "age"), district = c("district", "region", "area", "municipality"))
  for (k in names(guesses)) {
    hit <- hdr[tolower(hdr) %in% guesses[[k]]]
    ex$data$columns[[k]] <- if (length(hit)) hit[1] else paste0("TODO_", k)
  }
  c(sprintf("# DRAFT spec for %s, generated by the dashboard from specs/example_outbreak.yaml.", data_file),
    "# Check every value (column mapping, cutoff date, districts, generation interval and its source)",
    "# before running. Claude can complete it: leave a note with 'Ask Claude to draft this spec'.",
    "", as.yaml(ex, indent.mapping.sequence = TRUE))
}

# ---- notes -------------------------------------------------------------------------------------
NOTE_DIR <- rp("feedback", "notes")
dir.create(NOTE_DIR, showWarnings = FALSE, recursive = TRUE)
NOTE_STATUSES <- c("open", "in_progress", "done", "wontfix")

list_notes <- function() {
  f <- list.files(NOTE_DIR, pattern = "\\.json$", full.names = TRUE)
  n <- lapply(f, read_json_safe)
  n <- Filter(Negate(is.null), n)
  n[order(vapply(n, function(x) x$created %||% "", ""), decreasing = TRUE)]
}
notes_signature <- function() { f <- list.files(NOTE_DIR, full.names = TRUE); paste(basename(f), mtime(f), collapse = "|") }

add_note <- function(text, kind = "issue", run_id = NULL, stage = NULL, check = NULL, skill = NULL, file = NULL, author = "reviewer") {
  id <- paste0(format(Sys.time(), "%Y%m%d-%H%M%S"), "-", paste(sample(c(0:9, letters[1:6]), 4, TRUE), collapse = ""))
  note <- list(id = id, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), author = author, kind = kind,
               target = Filter(Negate(is.null), list(run_id = run_id, stage = stage, check = check, skill = skill, file = file)),
               text = text, status = "open", response = "", changed_files = list(), updated = NULL)
  write_json(note, file.path(NOTE_DIR, paste0(id, ".json")), auto_unbox = TRUE, pretty = TRUE, null = "null")
  id
}
set_note_status <- function(id, status) {
  p <- file.path(NOTE_DIR, paste0(id, ".json")); n <- read_json_safe(p); if (is.null(n)) return(invisible())
  n$status <- status; n$updated <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S")
  write_json(n, p, auto_unbox = TRUE, pretty = TRUE, null = "null")
}
note_target <- function(n) {
  t <- n$target
  paste(c(if (!is.null(t$run_id)) paste("run", t$run_id), if (!is.null(t$stage)) paste("stage", t$stage),
          if (!is.null(t$check)) paste("check", t$check), if (!is.null(t$skill)) paste("skill", t$skill),
          if (!is.null(t$file)) paste("file", t$file)), collapse = " · ")
}
