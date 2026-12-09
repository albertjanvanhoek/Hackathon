#!/usr/bin/env Rscript
# Run dashboard: a live, self-contained overview of what a run (and the agent driving it) is doing.
#
# The harness re-renders <run_dir>/dashboard.html after every logged event; the page reloads itself
# every 2 s while the run is going and stops when it ends. outputs/index.html lists every run.
# Nothing here decides anything: the dashboard only reads the run folder (log.jsonl, manifest,
# run_status.json, the stage outputs and the validation, Z3 and OWL/SHACL results) and the agent
# activity log the guardrail hook writes (outputs/agent_activity.jsonl).
#
#   Rscript framework/dashboard.R <run_dir>        (re)render one run's dashboard
#   Rscript framework/dashboard.R --latest         the most recent run in outputs/
#   Rscript framework/dashboard.R --index [dir]    outputs/index.html: all runs and recent agent activity
# Set EPI_DASHBOARD=0 to switch rendering off in the harness (the ablation runner does, for clean timing).
suppressPackageStartupMessages({ library(jsonlite); library(yaml) })
if (!exists("%||%")) `%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a

DASH_GATES <- list(
  list(id = "run", label = "Stage script", event = "stage_run", toggle = NA),
  list(id = "contract_check", label = "Contract", event = "stage_contract", toggle = "contract_check"),
  list(id = "validator", label = "Validator", event = "stage_validate", toggle = "validator"),
  list(id = "z3", label = "Z3 proofs", event = "stage_formal", toggle = "z3"),
  list(id = "semantic", label = "OWL / SHACL", event = "stage_semantic", toggle = "semantic"),
  list(id = "integrity", label = "Integrity", event = "stage_done", toggle = "integrity"))

dash_json <- function(p) if (file.exists(p)) tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL) else NULL
dash_jsonl <- function(p) {
  if (!file.exists(p)) return(list())
  Filter(Negate(is.null), lapply(readLines(p, warn = FALSE), function(l) tryCatch(fromJSON(l, simplifyVector = FALSE), error = function(e) NULL)))
}
dash_time <- function(x) as.POSIXct(x %||% NA_character_, format = "%Y-%m-%dT%H:%M:%S")
dash_tail <- function(p, n = 12) if (file.exists(p)) tail(readLines(p, warn = FALSE), n) else character()

# ---- the run as data ----------------------------------------------------------------------------
dashboard_data <- function(run_dir, root = Sys.getenv("EPI_ROOT", ".")) {
  manifest <- dash_json(file.path(run_dir, "manifest.json")) %||% list()
  spec <- tryCatch(read_yaml(file.path(run_dir, "input", "spec.yaml")), error = function(e) list())
  contracts <- tryCatch(read_yaml(file.path(root, "contracts.yaml")), error = function(e) list(stages = list()))
  q <- dash_json(file.path(run_dir, "00_protocol", "question.json"))
  ev <- dash_jsonl(file.path(run_dir, "log.jsonl"))
  status_file <- dash_json(file.path(run_dir, "run_status.json"))
  kinds <- vapply(ev, function(e) e$event %||% "", "")
  last_end <- if (any(kinds == "run_end")) max(which(kinds == "run_end")) else 0L
  last_go <- if (any(kinds %in% c("run_start", "resume"))) max(which(kinds %in% c("run_start", "resume"))) else 0L
  finished <- last_end > 0 && last_end > last_go
  status <- if (finished) ev[[last_end]]$status %||% "unknown" else "running"
  message <- if (finished) ev[[last_end]]$message %||% "" else ""
  details <- if (finished) unlist(ev[[last_end]]$details) %||% character() else character()
  on <- manifest$components %||% list()
  enabled <- function(t) is.na(t) || is.null(on[[t]]) || !identical(on[[t]], FALSE)
  checkpoints <- unlist(spec$checkpoints) %||% character()
  eval_mode <- identical(manifest$mode, "evaluation")
  started <- dash_time(ev[[which(kinds == "run_start")[1] %||% 1]]$time %||% manifest$created)
  ended <- if (finished) dash_time(ev[[last_end]]$time) else Sys.time()

  # current step: the last step_start not yet followed by its result event
  now <- NULL
  if (!finished && length(ev)) {
    ss <- which(kinds == "step_start")
    if (length(ss)) {
      e <- ev[[max(ss)]]
      res_event <- c(run = "stage_run", validator = "stage_validate", z3 = "stage_formal", semantic = "stage_semantic")[[e$step %||% "run"]]
      later <- if (max(ss) < length(ev)) kinds[(max(ss) + 1):length(ev)] else character()
      if (!any(later == res_event)) now <- list(stage = e$stage, step = e$step, since = e$time)
      else if (!any(later == "stage_done")) now <- list(stage = e$stage, step = "between", since = ev[[length(ev)]]$time)
    }
  }

  stages <- lapply(contracts$stages, function(st) {
    name <- st$name
    se <- Filter(function(e) identical(e$stage, name), ev)
    sk <- vapply(se, function(e) e$event %||% "", "")
    last_of <- function(k) if (any(sk == k)) se[[max(which(sk == k))]] else NULL
    started_stage <- any(sk %in% c("step_start", "stage_run"))
    gates <- lapply(DASH_GATES, function(g) {
      if (g$id == "semantic" && !length(st$semantic)) return(list(state = "na", note = "no semantic checks for this stage"))
      if (!enabled(g$toggle)) return(list(state = "off", note = "switched off in this evaluation run"))
      e <- last_of(g$event)
      if (!is.null(e)) {
        bad <- (!is.null(e$exit_code) && !identical(as.integer(e$exit_code), 0L)) || length(unlist(e$problems)) > 0
        return(list(state = if (bad) "failed" else "passed", seconds = e$seconds, problems = unlist(e$problems) %||% character()))
      }
      if (!is.null(now) && identical(now$stage, name) && identical(now$step, g$id)) return(list(state = "running", since = now$since))
      if (g$id == "integrity" && finished && status == "integrity_failure" && grepl(sprintf("'%s'", name), message, fixed = TRUE))
        return(list(state = "failed", problems = details))
      if (g$id == "contract_check" && !is.null(last_of("stage_run")) && finished && grepl(sprintf("'%s' violates its contract", name), message, fixed = TRUE))
        return(list(state = "failed", problems = details))
      list(state = if (finished || (started_stage && !is.null(now) && !identical(now$stage, name))) "not_reached" else "pending")
    })
    names(gates) <- vapply(DASH_GATES, `[[`, "", "id")
    val <- dash_json(file.path(run_dir, st$dir, "validation.json"))
    frm <- dash_json(file.path(run_dir, "formal", paste0(name, ".json")))
    sem <- dash_json(file.path(run_dir, "semantic", paste0(name, ".json")))
    crash <- if (identical(gates$run$state, "failed")) dash_tail(file.path(run_dir, paste0(st$dir, "_run.log"))) else character()
    outs <- names(st$outputs) %||% character()        # contracts.yaml: outputs is a map file -> columns
    list(name = name, dir = st$dir, skill = basename(st$skill %||% ""), description = st$description %||% "",
         checkpoint = name %in% checkpoints && !eval_mode,
         approved = !is.null(dash_json(file.path(run_dir, "approvals", paste0(name, ".json")))),
         done = file.exists(file.path(run_dir, "stages", paste0(name, ".json"))),
         seconds = sum(vapply(se, function(e) as.numeric(e$seconds %||% 0), 0)),
         gates = gates, outputs = lapply(outs[nzchar(outs)], function(o) list(file = o, exists = file.exists(file.path(run_dir, st$dir, o)))),
         validation = lapply(val$checks %||% list(), function(c) list(id = c$id, passed = isTRUE(c$passed), detail = c$detail %||% "")),
         formal = lapply(frm$obligations %||% list(), function(o) list(id = o$id, kind = o$kind, expect = o$expect, got = o$got,
                                                                       passed = isTRUE(o$passed), description = o$description %||% "")),
         semantic = lapply(sem$checks %||% list(), function(c) list(id = c$id, passed = isTRUE(c$passed), focus = c$focus_nodes,
                                                                   violations = c$violations, warnings = c$warnings %||% 0,
                                                                   description = c$description %||% "", messages = unlist(c$messages) %||% character())),
         crash = crash)
  })

  # agent activity (guardrail hook) in the run's time window, plus the minutes before it started
  agent <- dash_jsonl(file.path(root, "outputs", "agent_activity.jsonl"))
  t_from <- started - 15 * 60
  agent <- Filter(function(a) { t <- dash_time(a$time); !is.na(t) && t >= t_from && t <= ended + 5 }, agent)

  timeline <- c(lapply(ev, function(e) list(time = e$time, who = "pipeline", event = e$event, stage = e$stage %||% "",
                                          step = e$step %||% "", exit_code = e$exit_code, seconds = e$seconds,
                                          problems = unlist(e$problems) %||% character(), status = e$status %||% "",
                                          message = e$message %||% "", approver = e$approver %||% "", mode = e$mode %||% "")),
                lapply(agent, function(a) list(time = a$time, who = "agent", tool = a$tool %||% "", target = a$target %||% "",
                                             decision = a$decision %||% "allowed", reason = a$reason %||% "")))
  # newest first; within one second, the order in which things were logged (pipeline before agent)
  ord <- order(vapply(timeline, function(x) x$time %||% "", ""), seq_along(timeline), decreasing = TRUE)

  list(generated = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"),
       run = list(id = manifest$run_id %||% basename(run_dir), dir = normalizePath(run_dir), mode = manifest$mode %||% "",
                  status = status, message = message, details = details, finished = finished,
                  started = format(started, "%Y-%m-%dT%H:%M:%S"), elapsed = round(as.numeric(difftime(ended, started, units = "secs"))),
                  components = lapply(c("contract_check", "validator", "z3", "semantic", "integrity"), function(t) list(id = t, on = enabled(t))),
                  solver = manifest$solver %||% "", git = substr(manifest$git %||% "", 1, 12)),
       question = list(title = spec$analysis$question %||% spec$fair$title %||% "", text = spec$question$text %||% q$text %||% "",
                       locked = !is.null(q),
                       peco = lapply(c("population", "exposure", "comparator", "outcome"), function(k)
                         list(key = k, text = (q[[k]]$description %||% spec$question[[k]]$description) %||% "")),
                       effect = q$effect_measure$definition %||% spec$question$effect_measure %||% "",
                       confidence = q$effect_measure$confidence_level %||% spec$question$confidence_level %||% ""),
       gates = lapply(DASH_GATES, function(g) list(id = g$id, label = g$label)),
       stages = stages, now = now, timeline = timeline[ord][seq_len(min(length(ord), 400))],
       agent_calls = length(agent), agent_blocked = sum(vapply(agent, function(a) identical(a$decision, "blocked"), TRUE)))
}

# ---- rendering ---------------------------------------------------------------------------------
dash_template <- function(root) {
  p <- file.path(root, "framework", "dashboard_template.html")
  paste(readLines(p, warn = FALSE), collapse = "\n")
}
dash_write <- function(html, path) {
  tmp <- paste0(path, ".tmp")
  writeLines(html, tmp, useBytes = TRUE)
  file.rename(tmp, path)
}
dash_embed <- function(x) gsub("</", "<\\/", toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA), fixed = TRUE)

render_dashboard <- function(run_dir, root = Sys.getenv("EPI_ROOT", ".")) {
  d <- dashboard_data(run_dir, root)
  html <- dash_template(root)
  html <- sub("__REFRESH__", if (d$run$finished) "" else '<meta http-equiv="refresh" content="2">', html, fixed = TRUE)
  html <- sub("__TITLE__", sprintf("%s: %s", d$run$status, d$run$id), html, fixed = TRUE)
  html <- sub("__DATA__", dash_embed(d), html, fixed = TRUE)
  dash_write(html, file.path(run_dir, "dashboard.html"))
  invisible(file.path(run_dir, "dashboard.html"))
}

render_index <- function(out_dir, root = Sys.getenv("EPI_ROOT", ".")) {
  runs <- list.dirs(out_dir, recursive = FALSE)
  runs <- runs[file.exists(file.path(runs, "manifest.json"))]
  rows <- lapply(runs, function(r) {
    m <- dash_json(file.path(r, "manifest.json")); ev <- dash_jsonl(file.path(r, "log.jsonl"))
    k <- vapply(ev, function(e) e$event %||% "", "")
    le <- if (any(k == "run_end")) max(which(k == "run_end")) else 0L
    lg <- if (any(k %in% c("run_start", "resume"))) max(which(k %in% c("run_start", "resume"))) else 0L
    list(id = m$run_id %||% basename(r), mode = m$mode %||% "", created = m$created %||% "",
         status = if (le > lg && le > 0) ev[[le]]$status %||% "unknown" else "running",
         message = if (le > lg && le > 0) ev[[le]]$message %||% "" else "",
         done = length(list.files(file.path(r, "stages"), pattern = "\\.json$")),
         disabled = unlist(m$disabled) %||% character(),
         link = paste0(basename(r), "/dashboard.html"), has_dashboard = file.exists(file.path(r, "dashboard.html")))
  })
  rows <- rows[order(vapply(rows, `[[`, "", "created"), decreasing = TRUE)]
  agent <- rev(tail(dash_jsonl(file.path(root, "outputs", "agent_activity.jsonl")), 60))
  d <- list(index = TRUE, generated = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), runs = rows, folder = normalizePath(out_dir),
            n_stages = length(read_yaml(file.path(root, "contracts.yaml"))$stages), agent = agent)
  html <- dash_template(root)
  html <- sub("__REFRESH__", if (any(vapply(rows, function(r) r$status %in% c("running"), TRUE))) '<meta http-equiv="refresh" content="3">' else "", html, fixed = TRUE)
  html <- sub("__TITLE__", "epi-pipeline runs", html, fixed = TRUE)
  html <- sub("__DATA__", dash_embed(d), html, fixed = TRUE)
  dash_write(html, file.path(out_dir, "index.html"))
  invisible(file.path(out_dir, "index.html"))
}

# ---- command line ---------------------------------------------------------------------------------
if (sys.nframe() == 0L) {
  args <- commandArgs(trailingOnly = TRUE)
  root <- normalizePath(Sys.getenv("EPI_ROOT", "."))
  if (!file.exists(file.path(root, "contracts.yaml"))) stop("run from the epi-pipeline/ folder")
  if (length(args) && args[1] == "--index") {
    cat(render_index(if (length(args) > 1) args[2] else file.path(root, "outputs"), root), "\n")
  } else {
    rd <- if (length(args) && args[1] == "--latest") {
      runs <- list.dirs(file.path(root, "outputs"), recursive = FALSE)
      runs <- runs[file.exists(file.path(runs, "manifest.json"))]
      if (!length(runs)) stop("no runs in outputs/")
      runs[which.max(file.mtime(file.path(runs, "log.jsonl")))]
    } else if (length(args)) args[1] else stop("usage: Rscript framework/dashboard.R <run_dir> | --latest | --index [dir]")
    cat(render_dashboard(rd, root), "\n")
  }
}
