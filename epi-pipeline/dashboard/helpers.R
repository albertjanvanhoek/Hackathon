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
  st <- read_json_safe(file.path(dir, "run_status.json"))
  at <- if (length(st$completed_stages)) tail(unlist(st$completed_stages), 1) else ""
  sp <- tryCatch(read_yaml(file.path(dir, "input", "spec.yaml")), error = function(e) list())
  list(id = basename(dir), dir = dir, root = basename(dirname(dir)),
       title = if (identical(m$mode, "evaluation")) paste("Test case:", sub("_\\d{8}-\\d{6}_[0-9a-f]+$", "", sub("^eval-", "", basename(dir))))
               else txt(sp$analysis$question %||% sp$analysis$id %||% basename(dir)),
       paused_at = at, approved = nzchar(at) && file.exists(file.path(dir, "approvals", paste0(at, ".json"))),
       stale = is_stale(dir, m),
       evaluation = identical(m$mode, "evaluation"), created = m$created %||% "",
       spec_source = m$spec_source %||% "", raw_source = m$raw_source %||% "",
       status = run_state(dir, ev), n_done = length(done), verdict = res$verdict %||% "",
       hypothesis = if (isTRUE(res$hypothesis$present)) res$hypothesis$outcome else "")
}

# The pipeline code's digest now (as framework/lib.R computes it), recomputed only when a code file changes.
# A paused run started with other code can no longer be approved or resumed (the approval is bound to the code).
code_digest_cache <- new.env()
current_code_digest <- function() {
  old <- setwd(ROOT); on.exit(setwd(old))
  f <- LIB$code_files(); key <- paste(f, mtime(f), collapse = "|")
  if (!identical(key, code_digest_cache$key)) {
    code_digest_cache$key <- key
    code_digest_cache$val <- tryCatch(LIB$code_digest(), error = function(e) "")
  }
  code_digest_cache$val
}
is_stale <- function(dir, m = read_json_safe(file.path(dir, "manifest.json"))) {
  st <- read_json_safe(file.path(dir, "run_status.json"))
  identical(st$status, "paused") && nzchar(m$code_digest %||% "") && !identical(m$code_digest, current_code_digest())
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
source(rp("framework", "approval.R"), local = LIB)   # the Approve button (PIN chosen in the terminal by dashboard/start.R)
pin_state <- function() LIB$pin_state()              # "on", "off" or "locked"
approve_in_dashboard <- function(dir, stage, by, note, pin) {
  old <- setwd(ROOT); on.exit(setwd(old))
  tryCatch(LIB$approve_with_pin(dir, stage, by, note, pin), error = function(e) list(ok = FALSE, message = conditionMessage(e)))
}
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

# ---- the analysis path: the five steps a person goes through ----------------------------------
# The pipeline's stages map onto them; each checkpoint belongs to the step it concludes:
# protocol -> Question, clean -> Data, model -> Run.
PHASES <- c(question = "Question", data = "Data", run = "Run", results = "Results", learn = "Learn")
PHASE_STAGES <- list(question = "protocol", data = "clean", run = c("analyse", "model", "visualise", "report", "package"))
STAGE_PLAIN <- c(protocol = "research question", clean = "data cleaning", analyse = "counts and incidence",
                 model = "growth model", visualise = "figures", report = "report", package = "research package")
CHECKPOINT_WHAT <- c(protocol = "the research question as it will be answered, and the data dictionary",
                     clean = "the cleaning: the counts, the flagged records and every change that was made",
                     model = "the estimates and the onset-completeness diagnostic")
phase_of_stage <- function(s) names(PHASE_STAGES)[vapply(PHASE_STAGES, function(x) s %in% x, TRUE)]

# state of each step for a run: done, your_turn, failed, active, ready or todo
run_phases <- function(stages, status) {
  st <- setNames(vapply(stages, `[[`, "", "state"), vapply(stages, `[[`, "", "stage"))
  ph <- vapply(names(PHASE_STAGES), function(p) {
    s <- st[PHASE_STAGES[[p]]]
    if (all(s %in% c("passed", "approved"))) "done"
    else if (any(s == "awaiting approval")) "your_turn"
    else if (any(s %in% c("failed", "interrupted"))) "failed"
    else if (any(s %in% c("running", "passed", "approved"))) "active"
    else "todo"
  }, "")
  fin <- if (identical(status, "completed")) "ready" else "todo"
  c(ph, results = fin, learn = fin)
}
current_phase <- function(ph) {
  open <- names(PHASE_STAGES)[ph[names(PHASE_STAGES)] != "done"]
  if (length(open)) open[1] else "results"
}

# ---- reading a spec as a checklist ---------------------------------------------------------------
txt <- function(x) if (is.null(x)) "" else paste(unlist(x), collapse = ", ")
is_filled <- function(x) {
  v <- trimws(as.character(unlist(x)))
  length(v) > 0 && all(nzchar(v)) && !any(grepl("to be filled in|^TODO", v, ignore.case = TRUE))
}
sel_text <- function(x, what) if (is.null(x) || identical(x, "all")) paste("all", what) else paste0(what, ": ", txt(x))
region_text <- function(r) {
  if (is.null(r) || !length(r)) return("no region stated")
  k <- names(r)[1]; v <- unlist(r[[1]])
  switch(k, at_least = sprintf("r ≥ %s per day", v), at_most = sprintf("r ≤ %s per day", v),
         between = sprintf("%s ≤ r ≤ %s per day", v[1], v[2]), outside = sprintf("r < %s or r > %s per day", v[1], v[2]),
         paste(k, txt(v)))
}
EFFECT_PLAIN <- c(log_incidence_rate_ratio_per_day = "growth rate r per day (exp(r) is the day-to-day rate ratio)")

# the protocol items the Question step must pin down
question_items <- function(s) {
  q <- s$question %||% list(); h <- s$hypothesis; pop <- q$population %||% list()
  age <- pop$age_years
  age_txt <- if (is.null(age) || identical(age, "all")) "all ages" else sprintf("ages %s to %s", age[[1]], age[[2]])
  fw <- s$model$fit_window
  em <- txt(q$effect_measure)
  list(
    list(label = "Research question", ok = is_filled(q$text), value = txt(q$text)),
    list(label = "Population", ok = is_filled(pop$description),
         value = sprintf("%s (%s; %s; %s)", txt(pop$description), sel_text(pop$districts, "districts"), sel_text(pop$sex, "sexes"), age_txt)),
    list(label = "Exposure versus comparator", ok = is_filled(q$exposure$description) && is_filled(q$comparator$description),
         value = sprintf("%s versus %s", txt(q$exposure$description), txt(q$comparator$description))),
    list(label = "Outcome", ok = is_filled(q$outcome$description), value = txt(q$outcome$description)),
    list(label = "Time frame", ok = is_filled(s$data$cutoff_date) && is_filled(fw),
         value = sprintf("data up to %s; fit window %s", txt(s$data$cutoff_date),
                         if (identical(fw, "auto")) "chosen automatically from the data" else paste(unlist(fw), collapse = " to "))),
    list(label = "Effect measure", ok = is_filled(q$effect_measure),
         value = sprintf("%s, with a %s%% interval", if (em %in% names(EFFECT_PLAIN)) EFFECT_PLAIN[[em]] else em, 100 * (q$confidence_level %||% 0.95))),
    list(label = "Hypothesis", optional = TRUE, ok = !is.null(h) && is_filled(h$statement) && length(unlist(h$region)) > 0,
         value = if (is.null(h)) "None stated. Without one the analysis is descriptive: it estimates, but tests no expectation."
                 else sprintf("%s (%s). Why you expect it: %s", txt(h$statement), region_text(h$region), txt(h$rationale %||% "not given"))))
}

raw_header <- function(raw) if (is.character(raw) && length(raw) == 1 && file.exists(rp(raw)))
  names(read.csv(rp(raw), nrows = 1, check.names = FALSE)) else NULL

# the items the Data step must pin down, and the column mapping
data_items <- function(s) {
  raw <- s$data$raw_path; hdr <- raw_header(raw)
  cols <- unlist(s$data$columns)
  gi <- s$model$generation_interval
  list(
    list(label = "Data file", ok = !is.null(hdr), value = if (is.null(hdr)) sprintf("%s not found", txt(raw)) else txt(raw)),
    list(label = "Columns", ok = !is.null(hdr) && length(cols) > 0 && all(cols %in% hdr),
         value = sprintf("%d of %d matched to a column in your file", sum(cols %in% hdr), length(cols))),
    list(label = "Data cutoff date", ok = is_filled(s$data$cutoff_date), value = txt(s$data$cutoff_date)),
    list(label = "District list", ok = is_filled(s$reference$districts), value = txt(s$reference$districts)),
    list(label = "Generation interval", ok = is_filled(gi$mean) && is_filled(gi$sd),
         value = sprintf("mean %s days, sd %s days (state its literature source in the spec)", txt(gi$mean), txt(gi$sd))))
}
column_mapping <- function(s) {
  cols <- unlist(s$data$columns); hdr <- raw_header(s$data$raw_path)
  if (!length(cols)) return(NULL)
  data.frame(needed = names(cols), `column in your file` = unname(cols), found = ifelse(unname(cols) %in% hdr, "✓", "✗"), check.names = FALSE)
}

COLUMN_GUESSES <- list(case_id = c("case_id", "id", "caseid", "case"), date_onset = c("date_onset", "onset", "onset_date", "symptom_onset"),
                       date_report = c("date_report", "reported", "report_date", "date_reported", "notification_date"),
                       sex = c("sex", "gender"), age_years = c("age_years", "age"), district = c("district", "region", "area", "municipality"))

# point a spec text at a data file and guess its column mapping; comments in the spec are kept
set_spec_data <- function(text, data_file) {
  L <- strsplit(text, "\n", fixed = TRUE)[[1]]
  L <- sub("^(\\s*raw_path:\\s*)[^#]*?(\\s*#.*)?$", paste0("\\1data/raw/", data_file, "\\2"), L)
  hdr <- names(read.csv(rp("data", "raw", data_file), nrows = 1, check.names = FALSE))
  start <- grep("^  columns:\\s*(#.*)?$", L)
  if (length(start)) {
    i <- start[1] + 1
    while (i <= length(L) && grepl("^\\s{4,}\\S", L[i])) {
      m <- regmatches(L[i], regexec("^(\\s+)([a-z_]+):\\s*([^#]*?)\\s*(#.*)?$", L[i]))[[1]]
      if (length(m) && m[3] %in% names(COLUMN_GUESSES) && !(m[4] %in% hdr)) {
        hit <- hdr[tolower(hdr) %in% COLUMN_GUESSES[[m[3]]]]
        L[i] <- paste0(m[2], m[3], ": ", if (length(hit)) hit[1] else paste0("TODO_", m[3]), if (nzchar(m[5])) paste0("   ", m[5]) else "")
      }
      i <- i + 1
    }
  }
  paste(L, collapse = "\n")
}

# a new spec: the example's text (comments included) under a new analysis id
new_spec_text <- function(id) {
  L <- readLines(rp("specs", "example_outbreak.yaml"), warn = FALSE)
  L <- sub("^(\\s*id:\\s*)example_outbreak\\b", paste0("\\1", id), L)
  L <- sub("^(  cutoff_date:\\s*)[^#]*", "\\1\"to be filled in\"   ", L)
  L <- c(sprintf("# Spec for '%s', started from specs/example_outbreak.yaml: the question is agreed in the question conversation; replace the data and choices with yours.", id), L)
  # the example's question is not yours: start from an empty one (dashboard/interview.R)
  blank <- modifyList(empty_card(), list(title = "to be filled in", disease = "to be filled in"))
  strsplit(apply_card_to_spec(paste(L, collapse = "\n"), blank), "\n", fixed = TRUE)[[1]]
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
