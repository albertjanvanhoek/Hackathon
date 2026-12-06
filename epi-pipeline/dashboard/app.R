# epi-pipeline dashboard: provide data, run the pipeline, follow progress, inspect every
# stage's checks and outputs, run the evaluations, and leave review notes for the agent.
#
#   cd epi-pipeline
#   Rscript dashboard/start.R            # http://127.0.0.1:8787
#
# Approvals stay human-only in a terminal (framework/approve.R); the dashboard shows the command.

suppressPackageStartupMessages({ library(shiny); library(bslib); library(DT) })
ROOT <- normalizePath(Sys.getenv("EPI_ROOT", ".."), winslash = "/")
source(file.path(ROOT, "dashboard", "helpers.R"), local = TRUE)

for (d in c("outputs", "evals/runs")) dir.create(rp(d), showWarnings = FALSE, recursive = TRUE)
addResourcePath("outputs", rp("outputs"))
addResourcePath("evalruns", rp("evals/runs"))

EVAL_KINDS <- c("lint", "requirements", "architecture", "score", "probes")
STATE_STYLE <- c(passed = "success", approved = "success", completed = "success", running = "primary",
                 "awaiting approval" = "warning", paused = "warning", pending = "secondary",
                 failed = "danger", integrity_failure = "danger", invalid = "danger", interrupted = "dark")
STATE_ICON <- c(passed = "✓", approved = "✓", completed = "✓", running = "▶",
                "awaiting approval" = "⏸", paused = "⏸", pending = "·",
                failed = "✗", integrity_failure = "✗", interrupted = "?")
badge <- function(state, text = state) span(class = paste0("badge text-bg-", STATE_STYLE[[state]] %||% "secondary"), text)
pre_box <- function(x, h = "300px") tags$pre(class = "small bg-body-tertiary p-2 border rounded",
                                             style = sprintf("max-height:%s;overflow:auto;white-space:pre-wrap", h), x)
kv_table <- function(x) {
  x <- Filter(function(v) !is.list(v) || length(v) == 0, x)
  if (!length(x)) return(NULL)
  tags$table(class = "table table-sm small w-auto", tags$tbody(
    lapply(names(x), function(k) tags$tr(tags$th(class = "fw-normal text-body-secondary pe-3", k),
                                          tags$td(paste(format(unlist(x[[k]])), collapse = ", "))))))
}
df_table <- function(df, digits = 3) {
  if (is.null(df) || !nrow(df)) return(p(class = "text-body-secondary small", "(empty)"))
  df[] <- lapply(df, function(c) if (is.numeric(c)) signif(c, digits + 1) else c)
  tags$table(class = "table table-sm small w-auto",
             tags$thead(tags$tr(lapply(names(df), tags$th))),
             tags$tbody(lapply(seq_len(nrow(df)), function(i) tags$tr(lapply(df[i, ], function(v) tags$td(format(v)))))))
}
dt <- function(df, n = 10) datatable(df, rownames = FALSE, filter = "top", class = "compact stripe",
                                     options = list(pageLength = n, scrollX = TRUE, dom = "tip"))
checks_table <- function(v) {
  if (is.null(v)) return(p(class = "text-body-secondary small", "No validation yet."))
  tagList(
    p(badge(if (isTRUE(v$passed)) "passed" else "failed", if (isTRUE(v$passed)) "validator: all checks passed" else "validator: FAILED")),
    tags$table(class = "table table-sm small", tags$thead(tags$tr(tags$th(""), tags$th("check"), tags$th("detail"))),
      tags$tbody(lapply(v$checks, function(k) tags$tr(class = if (!isTRUE(k$passed)) "table-danger",
        tags$td(if (isTRUE(k$passed)) "✓" else "✗"), tags$td(tags$code(k$id)), tags$td(k$detail %||% ""))))))
}
formal_table <- function(f) {
  if (is.null(f)) return(p(class = "text-body-secondary small", "Not proved yet."))
  tagList(p(badge(if (isTRUE(f$passed)) "passed" else "failed", if (isTRUE(f$passed)) "all obligations discharged" else "FAILED"),
            span(class = "small text-body-secondary", " ", f$solver %||% "")),
    if (length(f$errors)) div(class = "alert alert-danger small", tags$ul(lapply(unlist(f$errors), tags$li))),
    tags$table(class = "table table-sm small", tags$tbody(lapply(f$obligations, function(o) tags$tr(class = if (!isTRUE(o$passed)) "table-danger",
      tags$td(if (isTRUE(o$passed)) "✓" else "✗"), tags$td(tags$code(o$id), br(), span(class = "text-body-secondary", o$kind)),
      tags$td(o$description %||% ""), tags$td(class = "text-nowrap", sprintf("%s (expect %s)", o$got %||% "", o$expect %||% "")))))))
}
semantic_table <- function(s) {
  if (is.null(s)) return(p(class = "text-body-secondary small", "Not checked yet."))
  tagList(p(badge(if (isTRUE(s$passed)) "passed" else "failed", if (isTRUE(s$passed)) "all shapes satisfied" else "FAILED")),
    tags$table(class = "table table-sm small", tags$tbody(lapply(s$checks, function(o) tags$tr(class = if (!isTRUE(o$passed)) "table-danger",
      tags$td(if (isTRUE(o$passed)) "✓" else "✗"), tags$td(tags$code(o$id)), tags$td(o$description %||% ""),
      tags$td(class = "text-nowrap", sprintf("%s nodes, %s violations", o$focus_nodes %||% "", o$violations %||% 0)),
      if (length(o$messages)) tags$td(class = "text-danger", paste(unlist(o$messages), collapse = " | ")))))))
}
img_or_none <- function(dir, rel, alt) {
  if (!file.exists(file.path(dir, rel))) return(NULL)
  tags$img(src = paste0(run_url(dir), "/", rel, "?v=", mtime(file.path(dir, rel))), alt = alt, class = "img-fluid border rounded mb-3",
           style = "max-width:900px")
}
human_cmd <- function(...) {
  cmd <- sprintf('cd "%s"; & "%s" %s', gsub("/", "\\\\", ROOT), gsub("/", "\\\\", RSCRIPT), paste(...))
  if (.Platform$OS.type != "windows") cmd <- sprintf('cd "%s" && Rscript %s', ROOT, paste(...))
  cmd
}
copy_box <- function(cmd) div(class = "d-flex gap-2 align-items-start mb-2",
  tags$pre(class = "small bg-dark text-light p-2 rounded flex-grow-1 mb-0", style = "white-space:pre-wrap", cmd),
  tags$button(class = "btn btn-sm btn-outline-secondary", onclick = sprintf("navigator.clipboard.writeText(%s)", toJSON(cmd, auto_unbox = TRUE)), "Copy"))

# ======================================================================================
ui <- page_navbar(
  title = "epi-pipeline", id = "nav", theme = bs_theme(version = 5, preset = "shiny"), fillable = FALSE,
  header = tags$head(tags$style(HTML("
    .run-item{cursor:pointer} .run-item.active{background:var(--bs-primary-bg-subtle)}
    .stage-step{flex:1;min-width:120px} .stage-step .bar{height:6px;border-radius:3px}
    #spec_text{font-family:var(--bs-font-monospace);font-size:.8rem}
    .markdown-body table{font-size:.85rem} .markdown-body img{max-width:900px;width:100%}"))),
  nav_panel("Runs",
    layout_sidebar(
      sidebar = sidebar(width = 360, title = "Runs",
        checkboxInput("show_evals", "Show evaluation runs (evals/runs)", FALSE),
        uiOutput("run_list")),
      uiOutput("run_view"))),
  nav_panel("New run",
    layout_columns(col_widths = c(5, 7),
      card(card_header("1 · Data"),
        p(class = "small text-body-secondary", "A raw linelist (CSV). Uploaded files go to ", code("data/raw/"),
          ", are never edited, and are not committed to git."),
        fileInput("upload", NULL, accept = ".csv", buttonLabel = "Upload CSV…"),
        selectInput("data_file", "Data file", choices = NULL),
        uiOutput("data_info"),
        DTOutput("data_preview")),
      card(card_header("2 · Spec  →  3 · Run"),
        p(class = "small text-body-secondary", "The spec maps your columns and sets the analysis choices. ",
          "See ", code("skills/epi-pipeline/SKILL.md"), " (Mode 1)."),
        layout_columns(col_widths = c(6, 6),
          selectInput("spec_file", "Spec", choices = NULL),
          div(class = "pt-4 d-flex gap-2 flex-wrap",
            actionButton("spec_draft", "Draft spec for this data", class = "btn-sm"),
            actionButton("spec_ask", "Ask Claude to draft it", class = "btn-sm"))),
        textAreaInput("spec_text", NULL, rows = 22, width = "100%"),
        div(class = "d-flex gap-2 mb-2",
          actionButton("spec_check", "Check spec", class = "btn-sm btn-outline-primary"),
          actionButton("spec_save", "Save spec", class = "btn-sm btn-outline-primary"),
          actionButton("run_start", "Start run", class = "btn-sm btn-primary")),
        uiOutput("spec_result"),
        uiOutput("run_job")))),
  nav_panel("Evaluate",
    layout_columns(col_widths = c(4, 8),
      card(card_header("Run checks"),
        p(class = "small text-body-secondary", "Mode 2 of the orchestrator skill: run these after every change."),
        actionButton("job_lint", "Lint skills and theories (seconds)", class = "btn-sm mb-2 w-100"),
        actionButton("job_req", "Z3: requirements traced (seconds)", class = "btn-sm mb-2 w-100"),
        actionButton("job_arch", "Z3: architecture model (seconds)", class = "btn-sm mb-2 w-100"),
        textInput("score_label", "Label for this evaluation", ""),
        actionButton("job_score", "Score evaluation cases (~1 min)", class = "btn-sm btn-primary mb-2 w-100"),
        actionButton("job_probes", "Adversarial probes (~10 min)", class = "btn-sm mb-2 w-100"),
        hr(),
        h6("Baseline"),
        uiOutput("baseline_info")),
      navset_card_tab(id = "eval_tabs",
        nav_panel("Output", uiOutput("eval_job")),
        nav_panel("Scoreboard", uiOutput("scoreboard")),
        nav_panel("History", plotOutput("history_plot", height = "260px"), DTOutput("history_table")),
        nav_panel("Calibration", uiOutput("calibration"))))),
  nav_panel("Skills",
    layout_sidebar(
      sidebar = sidebar(width = 260,
        radioButtons("skill", "Skill", choices = basename(list.dirs(rp("skills"), recursive = FALSE))),
        actionButton("skill_note", "Note on this skill", class = "btn-sm"),
        hr(), uiOutput("git_info")),
      navset_card_tab(id = "skill_tabs",
        nav_panel("SKILL.md", uiOutput("skill_md")),
        nav_panel("run.R", uiOutput("skill_run")),
        nav_panel("validate.R", uiOutput("skill_validate")),
        nav_panel("Changes", uiOutput("skill_diff")),
        nav_panel("History", uiOutput("skill_log"))))),
  nav_panel("Knowledge",
    layout_columns(col_widths = c(7, 5),
      card(card_header("Hypotheses tested so far (knowledge/ledger.jsonl)"),
        p(class = "small text-body-secondary", "Every completed analysis whose spec states a hypothesis adds one hash-chained line. ",
          "A revised hypothesis (version 2, 3, …) is only admitted if Z3 shows it accounts for every earlier run of its lineage ",
          "and can still be contradicted. Written by the harness only."),
        uiOutput("ledger")),
      card(card_header("Current theory (knowledge/THEORY.md)"), uiOutput("theory")))),
  nav_panel(uiOutput("notes_tab_title", inline = TRUE), value = "Notes",
    layout_columns(col_widths = c(7, 5),
      card(card_header(div(class = "d-flex justify-content-between align-items-center",
             "Review notes", div(class = "d-flex gap-2",
               selectInput("notes_filter", NULL, c("open + in progress" = "active", "all" = "all", "done" = "done"), width = "180px"),
               actionButton("note_general", "New note", class = "btn-sm")))),
        DTOutput("notes_table")),
      card(card_header("Note"), uiOutput("note_detail")))),
  nav_spacer(),
  nav_item(uiOutput("live_badge"))
)

# ======================================================================================
server <- function(input, output, session) {
  sel_run <- reactiveVal(NULL)
  run_job_id <- reactiveVal(NULL); eval_job_id <- reactiveVal(NULL)
  tick <- reactiveTimer(1500)

  runs <- reactivePoll(1500, session, function() runs_signature(isTRUE(input$show_evals)),
                       function() list_runs(isTRUE(input$show_evals)))
  notes <- reactivePoll(2000, session, notes_signature, list_notes)

  output$live_badge <- renderUI({
    r <- runs(); n <- sum(vapply(r, function(x) x$status == "running", TRUE))
    if (n) span(class = "badge text-bg-primary", sprintf("%d running", n)) else NULL
  })
  output$notes_tab_title <- renderUI({
    n <- sum(vapply(notes(), function(x) x$status %in% c("open", "in_progress"), TRUE))
    tagList("Notes", if (n) span(class = "badge text-bg-warning ms-1", n))
  })

  # ---------------- run list ----------------
  observe({ r <- runs(); if (is.null(sel_run()) && length(r)) sel_run(r[[1]]$dir) })
  observeEvent(input$run_pick, sel_run(input$run_pick))
  output$run_list <- renderUI({
    r <- runs(); old <- older_runs()
    hidden <- if (old) p(class = "small text-body-secondary mt-2", sprintf("%d run(s) from an older pipeline version not shown.", old))
    if (!length(r)) return(tagList(p(class = "text-body-secondary small", "No runs yet. Start one under 'New run'."), hidden))
    tagList(div(class = "list-group small", lapply(r, function(x) {
      a(class = paste("list-group-item list-group-item-action run-item", if (identical(sel_run(), x$dir)) "active"),
        onclick = sprintf("Shiny.setInputValue('run_pick', %s, {priority: 'event'})", toJSON(x$dir, auto_unbox = TRUE)),
        div(class = "d-flex justify-content-between",
            strong(class = "text-truncate", style = "max-width:220px", sub("_\\d{8}-\\d{6}_[0-9a-f]+$", "", x$id)),
            badge(x$status, paste(STATE_ICON[[x$status]] %||% "", x$status))),
        div(class = "text-body-secondary", sub("T", " ", substr(x$created, 1, 16)), " · ", x$n_done, "/", length(STAGES), " stages",
            if (nzchar(x$verdict)) tagList(" · ", strong(x$verdict)),
            if (nzchar(x$hypothesis)) tagList(" · hypothesis ", strong(x$hypothesis))))
    })), hidden)
  })

  # ---------------- selected run ----------------
  run <- reactivePoll(1000, session,
    function() { d <- sel_run(); if (is.null(d)) "" else paste(d, mtime(file.path(d, "log.jsonl")),
                 mtime(file.path(d, "run_status.json")), length(list.files(file.path(d, "approvals")))) },
    function() {
      d <- sel_run(); if (is.null(d) || !dir.exists(d)) return(NULL)
      ev <- read_events(d)
      list(dir = d, id = basename(d), manifest = read_json_safe(file.path(d, "manifest.json")),
           status_file = read_json_safe(file.path(d, "run_status.json")), status = run_state(d, ev),
           events = ev, stages = stage_states(d), results = read_json_safe(file.path(d, "05_report", "results.json")))
    })

  # the tab set depends only on which run is selected, so live updates do not reset the open tab
  output$run_view <- renderUI({
    if (is.null(sel_run())) return(p("Select a run."))
    navset_card_tab(id = "run_tabs",
      nav_panel("Overview",
        uiOutput("run_header"),
        hr(),
        uiOutput("stage_tracker"),
        uiOutput("run_attention"),
        uiOutput("run_question"),
        uiOutput("run_result")),
      nav_panel("Protocol", uiOutput("tab_protocol")),
      nav_panel("Clean", uiOutput("tab_clean")),
      nav_panel("Analyse", uiOutput("tab_analyse")),
      nav_panel("Model", uiOutput("tab_model")),
      nav_panel("Visualise", uiOutput("tab_visualise")),
      nav_panel("Report", uiOutput("tab_report")),
      nav_panel("Package", uiOutput("tab_package")),
      nav_panel("Proofs", uiOutput("tab_proofs")),
      nav_panel("Log & provenance", uiOutput("tab_log")),
      nav_panel("Notes", uiOutput("tab_run_notes")))
  })

  output$run_header <- renderUI({
    r <- run(); req(r); m <- r$manifest
    div(class = "d-flex justify-content-between align-items-start",
      div(h4(class = "mb-1", r$id), div(class = "small text-body-secondary",
        m$mode, " · started ", sub("T", " ", substr(m$created, 1, 19)), " · spec ", code(m$spec_source), " · data ", code(m$raw_source))),
      div(class = "d-flex gap-2", badge(r$status, toupper(r$status)),
          actionButton("note_run", "Add note", class = "btn-sm")))
  })

  output$stage_tracker <- renderUI({
    r <- run(); req(r)
    div(class = "d-flex gap-2 mb-3", lapply(r$stages, function(s) {
      div(class = "stage-step",
        div(class = paste0("bar bg-", STATE_STYLE[[s$state]] %||% "secondary", if (s$state == "running") " progress-bar-striped progress-bar-animated")),
        div(class = "small mt-1", strong(s$stage), if (s$checkpoint) span(class = "text-body-secondary", " ⚑")),
        div(class = "small", badge(s$state, paste(STATE_ICON[[s$state]] %||% "", s$state)),
            if (s$seconds > 0) span(class = "text-body-secondary", sprintf(" %.1fs", s$seconds))),
        div(class = "d-flex flex-wrap gap-1 mt-1", lapply(names(s$steps), function(k) {
          st <- s$steps[[k]]
          if (st == "n/a") return(NULL)
          span(class = paste0("badge rounded-pill border ", switch(st, passed = "text-success border-success", failed = "text-bg-danger",
                 running = "text-bg-primary", off = "text-body-tertiary text-decoration-line-through", "text-body-secondary")),
               style = "font-weight:normal", title = paste(STEP_LABEL[[k]], st), STEP_LABEL[[k]])
        })))
    }))
  })

  output$run_question <- renderUI({
    r <- run(); req(r)
    q <- read_json_safe(file.path(r$dir, "00_protocol", "question.json"))
    if (is.null(q)) return(NULL)
    h <- q$hypothesis; hres <- r$results$hypothesis
    card(card_header("Research question (PECO, locked at the protocol checkpoint)"),
      p(em(q$text)),
      tags$table(class = "table table-sm small", tags$tbody(
        tags$tr(tags$th("Population"), tags$td(q$population$description)),
        tags$tr(tags$th("Exposure"), tags$td(q$exposure$description)),
        tags$tr(tags$th("Comparator"), tags$td(q$comparator$description)),
        tags$tr(tags$th("Outcome"), tags$td(q$outcome$description)),
        tags$tr(tags$th("Effect measure"), tags$td(code(q$effect_measure$id), " · ", q$effect_measure$definition)),
        tags$tr(tags$th("Time frame"), tags$td(q$time_frame$start %||% q$time_frame$start_rule, " to ", q$time_frame$end)))),
      if (isTRUE(h$present)) div(class = "border rounded p-2",
        strong(sprintf("Hypothesis %s (version %s), stated before the data: ", h$id, h$version)), h$statement,
        div(class = "small text-body-secondary", "Region for r: ", h$region_text %||% toJSON(h$region, auto_unbox = TRUE),
            if (!is.null(h$rationale)) paste0(" · rationale: ", h$rationale)),
        if (!is.null(hres)) div(class = "mt-1", "Outcome: ",
          badge(switch(hres$outcome, supported = "passed", contradicted = "failed", "paused"), hres$outcome), " ", hres$outcome_text))
      else p(class = "small text-body-secondary mb-0", "No hypothesis stated before the data: the analysis is descriptive. ",
             "Add one to the spec (", code("hypothesis:"), ") to test it and record the outcome in the knowledge ledger."))
  })

  output$run_attention <- renderUI({
    r <- run(); req(r)
    st <- r$status_file
    if (r$status == "paused") {
      stage <- tail(st$completed_stages, 1)
      cp <- read_text(file.path(r$dir, "CHECKPOINT.md"))
      approved <- file.exists(file.path(r$dir, "approvals", paste0(stage, ".json")))
      rel <- sub(paste0("^", ROOT, "/"), "", normalizePath(r$dir, winslash = "/"))
      return(card(class = "border-warning", card_header(class = "text-bg-warning", sprintf("Checkpoint: review '%s' before the run continues", stage)),
        HTML(md_html(sub("(?s)Approve \\(human only.*$", "", cp, perl = TRUE))),
        p(strong("1. Approve (human only), in your own terminal:")),
        copy_box(human_cmd(sprintf('framework/approve.R %s %s --by "Your Name"', rel, stage))),
        p(class = "small text-body-secondary", "It asks you to type the stage name. The approval is bound to the exact files you reviewed."),
        p(strong("2. Continue the run:")),
        div(class = "d-flex gap-2 align-items-center",
          actionButton("run_resume", "Resume run", class = paste("btn-sm", if (approved) "btn-primary" else "btn-outline-secondary")),
          if (approved) badge("approved", "approval found") else span(class = "small text-body-secondary", "waiting for approval"))))
    }
    if (r$status %in% c("failed", "integrity_failure", "invalid", "interrupted")) {
      failed <- Filter(function(s) s$state %in% c("failed", "interrupted"), r$stages)
      log <- if (length(failed)) {
        f <- file.path(r$dir, paste0(failed[[1]]$dir, c("_run.log", "_validate.log")))
        paste(unlist(lapply(f[file.exists(f)], function(x) c(paste("==", basename(x)), tail(readLines(x, warn = FALSE), 25)))), collapse = "\n")
      } else ""
      return(card(class = "border-danger", card_header(class = "text-bg-danger", paste("Run", r$status)),
        p(st$message %||% ""), if (length(st$details)) tags$ul(lapply(st$details, tags$li)),
        if (nzchar(log)) pre_box(log),
        p(class = "small text-body-secondary", "Fix the cause in the spec (or the stage's run.R in improvement mode) and start a new run. ",
          "Leave a note so Claude can pick it up.")))
    }
    if (r$status == "running") return(p(class = "text-primary", "▶ Running… this page updates by itself."))
    NULL
  })

  output$run_result <- renderUI({
    r <- run(); req(r); res <- r$results
    if (is.null(res)) return(NULL)
    est <- do.call(rbind, lapply(res$estimates, as.data.frame))
    tagList(
      card(card_header(div("Key finding  ", badge(if (res$verdict == "uncertain_observation") "paused" else "passed", res$verdict))),
        h5(res$headline), p(res$interpretation), p(class = "small text-body-secondary", "Estimand: ", res$estimand),
        df_table(est[, c("parameter", "estimate", "lower", "upper", "unit")])),
      layout_columns(col_widths = c(6, 6),
        img_or_none(r$dir, "04_visualise/epicurve.png", "epicurve"),
        img_or_none(r$dir, "04_visualise/growth_fit.png", "growth fit")))
  })

  stage_block <- function(r, stage, ...) {
    s <- r$stages[[match(stage, STAGES)]]
    d <- file.path(r$dir, STAGE_DIR[[stage]])
    logs <- file.path(r$dir, paste0(STAGE_DIR[[stage]], c("_run.log", "_validate.log", "_formal.log", "_semantic.log")))
    tagList(
      div(class = "d-flex justify-content-between align-items-center mb-2",
          div(badge(s$state, paste(STATE_ICON[[s$state]] %||% "", s$state)), " ", code(STAGE_SKILL[[stage]]),
              if (s$seconds > 0) span(class = "small text-body-secondary", sprintf(" · %.1fs", s$seconds))),
          actionButton(paste0("note_stage_", stage), "Note on this stage", class = "btn-sm")),
      if (s$state == "pending") p(class = "text-body-secondary", "Not run yet.") else tagList(
        if (length(s$problems)) div(class = "alert alert-danger small", tags$ul(lapply(s$problems, tags$li))),
        ...,
        layout_columns(col_widths = c(6, 6),
          tagList(h6(class = "mt-3", "Validator checks"), checks_table(validation(r$dir, stage))),
          tagList(h6(class = "mt-3", "Z3 proof obligations"), formal_table(formal_result(r$dir, stage)),
                  if (length(stage_of_contract(stage)$semantic)) tagList(h6("OWL/SHACL checks"), semantic_table(semantic_result(r$dir, stage))))),
        h6(class = "mt-3", "Logs"),
        lapply(logs[file.exists(logs)], function(f) tagList(div(class = "small text-body-secondary", basename(f)), pre_box(read_text(f), "160px")))))
  }

  output$tab_protocol <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "00_protocol")
    q <- read_json_safe(file.path(d, "question.json"))
    md <- read_text(file.path(d, "protocol.md"))
    stage_block(r, "protocol",
      p(class = "small text-body-secondary", "The research question is fixed before any data is read. Review ", code("protocol.md"),
        " and the data dictionary at the protocol checkpoint: every later stage is bound to this question."),
      if (nzchar(md)) div(class = "markdown-body border rounded p-3 mb-3", style = "max-height:60vh;overflow:auto", HTML(md_html(md))),
      if (!is.null(q$decision_rule)) tagList(h6("Decision rule (verdict → licensed claim)"),
        df_table(do.call(rbind, lapply(q$decision_rule, function(x) data.frame(verdict = x$verdict, condition = x$condition, licensed_claim = x$licensed_claim %||% ""))))),
      h6("Data dictionary"), DTOutput("tbl_dictionary"))
  })
  output$tbl_dictionary <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "00_protocol", "data_dictionary.csv"), colClasses = "character"); req(df); dt(df, 8) })

  output$tab_package <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "06_package")
    files <- if (dir.exists(d)) list.files(d, recursive = TRUE) else character()
    stage_block(r, "package",
      p(class = "small text-body-secondary", "A FAIR research object (RO-Crate) of the whole run: inputs, outputs, question, proofs and provenance. ",
        "Publishing or depositing it is a human decision."),
      if (length(files)) tagList(h6(sprintf("Contents (%d files)", length(files))), pre_box(paste(files, collapse = "\n"), "260px"),
        p(class = "small", "Anyone can re-check the proofs from the crate: ", code("sh 06_package/crate/formal/verify.sh"), " and ",
          code("sh 06_package/crate/semantic/verify.sh"), ".")))
  })

  output$tab_proofs <- renderUI({
    r <- run(); req(r)
    sets <- c(names(PRE_SETS), STAGES)
    rows <- do.call(rbind, lapply(sets, function(set) {
      f <- formal_result(r$dir, set); s <- semantic_result(r$dir, set)
      rbind(if (!is.null(f)) data.frame(set = set, layer = "Z3", passed = isTRUE(f$passed), checks = length(f$obligations),
                                        failing = paste(vapply(Filter(function(o) !isTRUE(o$passed), f$obligations), `[[`, "", "id"), collapse = ", ")),
            if (!is.null(s)) data.frame(set = set, layer = "OWL/SHACL", passed = isTRUE(s$passed), checks = length(s$checks),
                                        failing = paste(vapply(Filter(function(o) !isTRUE(o$passed), s$checks), `[[`, "", "id"), collapse = ", ")))
    }))
    tagList(p(class = "small text-body-secondary", "Every stage is checked by its validator, then by Z3 proof obligations ",
               "(framework/formal/theory/<stage>.smt2) and, where defined, by OWL 2 RL + SHACL shapes. Before any stage, Z3 checks the spec ",
               "and the hypothesis against the knowledge ledger."),
      df_table(rows),
      lapply(names(PRE_SETS), function(set) { f <- formal_result(r$dir, set); if (is.null(f)) return(NULL)
        tagList(h6(class = "mt-3", PRE_SETS[[set]], " (", code(paste0("formal/", set, ".smt2")), ")"), formal_table(f)) }))
  })

  output$tab_clean <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "01_clean")
    rep <- read_json_safe(file.path(d, "cleaning_report.json"))
    stage_block(r, "clean",
      if (!is.null(rep)) layout_columns(col_widths = c(4, 4, 4),
        tagList(h6("Counts"), kv_table(rep)),
        tagList(h6("Flags by issue"), kv_table(rep$flags_by_issue)),
        tagList(h6("Transformations by rule"), kv_table(rep$transformations_by_rule))),
      h6("Flags (anomalies that need a decision)"), DTOutput("tbl_flags"),
      h6(class = "mt-3", "Ledger (every transformation)"), DTOutput("tbl_ledger"))
  })
  output$tbl_flags <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "01_clean", "flags.csv"), colClasses = "character"); req(df); dt(df) })
  output$tbl_ledger <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "01_clean", "ledger.csv"), colClasses = "character"); req(df); dt(df) })

  output$tab_analyse <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "02_analyse")
    sm <- read_json_safe(file.path(d, "summary.json"))
    stage_block(r, "analyse",
      if (!is.null(sm)) layout_columns(col_widths = c(4, 4, 4),
        tagList(h6("Summary"), kv_table(sm)), tagList(h6("By district"), kv_table(sm$by_district)),
        tagList(h6("By age band"), kv_table(sm$by_age_band), h6("By sex"), kv_table(sm$by_sex))),
      layout_columns(col_widths = c(6, 6),
        tagList(h6("Weekly incidence"), df_table(read_csv_safe(file.path(d, "incidence_weekly.csv")))),
        tagList(h6("Onset-date completeness by report week"), df_table(read_csv_safe(file.path(d, "completeness_weekly.csv"))))))
  })

  output$tab_model <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "03_model")
    mr <- read_json_safe(file.path(d, "model_report.json"))
    stage_block(r, "model",
      h6("Estimates"), df_table(read_csv_safe(file.path(d, "estimates.csv"))),
      if (!is.null(mr)) layout_columns(col_widths = c(6, 6),
        tagList(h6("Fit"), kv_table(mr), if (length(mr$warnings)) div(class = "alert alert-warning small", tags$ul(lapply(mr$warnings, tags$li)))),
        tagList(h6("Onset-completeness diagnostic"), kv_table(mr$completeness_trend),
                h6("Assumptions"), tags$ul(class = "small", lapply(mr$assumptions, tags$li)))),
      img_or_none(r$dir, "04_visualise/growth_fit.png", "growth fit"))
  })

  output$tab_visualise <- renderUI({
    r <- run(); req(r); d <- file.path(r$dir, "04_visualise")
    figs <- read_json_safe(file.path(d, "figures.json"))
    stage_block(r, "visualise",
      lapply(figs, function(f) tagList(h6(f$title, span(class = "small text-body-secondary", sprintf(" · %s · %s plotted", f$source, f$total_plotted))),
                                       img_or_none(r$dir, file.path("04_visualise", f$file), f$title))))
  })

  output$tab_report <- renderUI({
    r <- run(); req(r)
    html <- report_html(r$dir)
    stage_block(r, "report", if (!is.null(html)) div(class = "markdown-body border rounded p-3", HTML(html)))
  })

  output$tab_log <- renderUI({
    r <- run(); req(r); m <- r$manifest
    ev <- do.call(rbind, lapply(r$events, function(e) data.frame(time = e$time %||% "", event = e$event %||% "",
      stage = e$stage %||% "", detail = paste(unlist(e[setdiff(names(e), c("time", "event", "stage"))]), collapse = " "))))
    tagList(h6("Event log (log.jsonl)"), df_table(ev),
      h6("Provenance (manifest.json)"),
      kv_table(list(run_id = m$run_id, mode = m$mode, spec = m$spec_source, spec_md5 = m$spec_md5, raw = m$raw_source,
                    raw_md5 = m$raw_md5, raw_lines = m$raw_lines, code_digest = m$code_digest,
                    git_commit = m$git$commit, git_dirty = m$git$dirty, contracts = m$contracts_version, R = m$r_version)),
      h6("Approvals"),
      { a <- list.files(file.path(r$dir, "approvals"), full.names = TRUE)
        if (!length(a)) p(class = "small text-body-secondary", "none") else
          df_table(do.call(rbind, lapply(a, function(f) { x <- read_json_safe(f); data.frame(stage = x$stage, approver = x$approver, time = x$time, note = x$note) }))) },
      h6("Spec used (input/spec.yaml)"), pre_box(read_text(file.path(r$dir, "input", "spec.yaml")), "400px"))
  })

  output$tab_run_notes <- renderUI({
    r <- run(); req(r)
    n <- Filter(function(x) identical(x$target$run_id, r$id), notes())
    tagList(actionButton("note_run2", "Add note", class = "btn-sm mb-2"),
            if (!length(n)) p(class = "small text-body-secondary", "No notes on this run.") else
              lapply(n, function(x) card(card_body(class = "small",
                div(badge(if (x$status == "done") "passed" else if (x$status == "open") "paused" else "pending", x$status), " ",
                    strong(x$kind), " · ", note_target(x), " · ", x$created),
                p(class = "mt-1 mb-1", x$text), if (nzchar(x$response %||% "")) div(class = "text-success", "Claude: ", x$response)))))
  })

  observeEvent(input$run_resume, {
    r <- run(); req(r)
    id <- start_job("run", c("run_pipeline.R", "--resume", sub(paste0("^", ROOT, "/"), "", normalizePath(r$dir, winslash = "/"))), "resume")
    showNotification("Resuming the run…", type = "message")
  })

  # ---------------- note modal ----------------
  note_modal <- function(run_id = NULL, stage = NULL, skill = NULL, kind = "issue", text = "") {
    nm_run(run_id)
    checks <- if (!is.null(run_id) && !is.null(stage)) {
      v <- validation(sel_run(), stage); vapply(v$checks %||% list(), function(k) k$id, "")
    } else character()
    showModal(modalDialog(title = "Review note for Claude", size = "l", easyClose = TRUE,
      p(class = "small text-body-secondary", "Saved in ", code("feedback/notes/"), ". Claude reads the open notes, changes the spec, a stage's run.R ",
        "or SKILL.md on a branch, reruns the evaluations and writes back what it did."),
      layout_columns(col_widths = c(4, 4, 4),
        selectInput("nm_kind", "Kind", c("issue (something is wrong)" = "issue", "idea (improvement)" = "idea",
                                         "request (task for Claude)" = "request", "question" = "question"), selected = kind),
        selectInput("nm_stage", "Stage", c("(whole run / general)" = "", STAGES), selected = stage %||% ""),
        selectInput("nm_check", "Check", c("(none)" = "", checks))),
      textInput("nm_skill", "Skill (optional)", skill %||% ""),
      textAreaInput("nm_text", "Note", text, rows = 6, width = "100%",
                    placeholder = "What did you see, what should change? E.g. 'district \"Nrth\" was not matched; edit distance 2 is common in our data'"),
      footer = tagList(modalButton("Cancel"), actionButton("nm_save", "Save note", class = "btn-primary"))))
  }
  nm_run <- reactiveVal(NULL)
  observeEvent(input$note_run, note_modal(run_id = run()$id))
  observeEvent(input$note_run2, note_modal(run_id = run()$id))
  for (s in STAGES) local({ st <- s; observeEvent(input[[paste0("note_stage_", st)]], note_modal(run_id = run()$id, stage = st, skill = basename(STAGE_SKILL[[st]]))) })
  observeEvent(input$skill_note, note_modal(skill = input$skill, kind = "idea"))
  observeEvent(input$note_general, note_modal())
  observeEvent(input$nm_save, {
    if (!nzchar(trimws(input$nm_text))) { showNotification("The note is empty.", type = "warning"); return() }
    nz <- function(x) if (is.null(x) || !nzchar(x)) NULL else x
    add_note(input$nm_text, input$nm_kind, run_id = nz(nm_run()), stage = nz(input$nm_stage), check = nz(input$nm_check), skill = nz(input$nm_skill))
    removeModal(); showNotification("Note saved. Tell Claude: “handle the dashboard notes”.", type = "message", duration = 6)
  })

  # ---------------- new run ----------------
  observe(updateSelectInput(session, "data_file", choices = data_files(), selected = data_files()[1]))
  observeEvent(input$upload, {
    f <- input$upload; dest <- rp("data", "raw", gsub("[^A-Za-z0-9_.-]", "_", f$name))
    if (file.exists(dest)) { showNotification(sprintf("%s already exists in data/raw; rename the file to add a new version.", basename(dest)), type = "error"); return() }
    file.copy(f$datapath, dest); Sys.chmod(dest, "0444")
    updateSelectInput(session, "data_file", choices = data_files(), selected = basename(dest))
    showNotification(sprintf("Saved data/raw/%s (read-only).", basename(dest)), type = "message")
  })
  data_df <- reactive({ req(input$data_file); read.csv(rp("data", "raw", input$data_file), colClasses = "character", check.names = FALSE) })
  output$data_info <- renderUI({ df <- data_df(); p(class = "small", sprintf("%d rows · columns: ", nrow(df)), code(paste(names(df), collapse = ", "))) })
  output$data_preview <- renderDT(datatable(head(data_df(), 200), rownames = FALSE, class = "compact", options = list(pageLength = 8, scrollX = TRUE, dom = "tip")))

  observe(updateSelectInput(session, "spec_file", choices = spec_files(), selected = "example_outbreak.yaml"))
  # selecting a data file selects its spec when one exists
  observeEvent(input$data_file, {
    s <- paste0(gsub("[^A-Za-z0-9_-]", "_", tools::file_path_sans_ext(input$data_file)), ".yaml")
    if (s %in% spec_files()) updateSelectInput(session, "spec_file", selected = s)
  }, ignoreInit = TRUE)
  spec_status <- reactiveVal(NULL)
  observeEvent(input$spec_file, { req(input$spec_file); updateTextAreaInput(session, "spec_text", value = read_text(rp("specs", input$spec_file))); spec_status(NULL) })
  observeEvent(input$spec_draft, {
    req(input$data_file)
    id <- gsub("[^A-Za-z0-9_-]", "_", tools::file_path_sans_ext(input$data_file)); dest <- rp("specs", paste0(id, ".yaml"))
    if (file.exists(dest)) { showNotification(sprintf("specs/%s.yaml exists already; selected it.", id), type = "warning") }
    else writeLines(draft_spec(input$data_file), dest)
    updateSelectInput(session, "spec_file", choices = spec_files(), selected = basename(dest))
    updateTextAreaInput(session, "spec_text", value = read_text(dest))
  })
  observeEvent(input$spec_ask, {
    req(input$data_file)
    note_modal(kind = "request", text = sprintf(paste0("Draft the spec for data/raw/%s (Mode 1 of skills/epi-pipeline/SKILL.md): ",
      "inspect the file read-only, map the columns, date formats, districts, cutoff date, and the generation interval for <pathogen> with its literature source. ",
      "Save it as specs/%s.yaml; I will check and start the run in the dashboard."), input$data_file,
      gsub("[^A-Za-z0-9_-]", "_", tools::file_path_sans_ext(input$data_file))))
  })
  observeEvent(input$spec_check, spec_status(check_spec_text(input$spec_text)))
  observeEvent(input$spec_save, {
    req(input$spec_file)
    if (input$spec_file == "example_outbreak.yaml") { showNotification("The example spec is the template; draft a new spec instead.", type = "warning"); return() }
    writeLines(input$spec_text, rp("specs", input$spec_file)); spec_status(check_spec_text(input$spec_text))
    showNotification(paste("Saved specs/", input$spec_file), type = "message")
  })
  output$spec_result <- renderUI({
    s <- spec_status(); if (is.null(s)) return(NULL)
    if (s$ok) div(class = "alert alert-success small py-2", "Spec passes the preflight check (contracts.yaml) and its columns exist in the data.")
    else div(class = "alert alert-danger small py-2", strong("Spec problems:"), tags$ul(lapply(s$errors, tags$li)))
  })
  observeEvent(input$run_start, {
    req(input$spec_file)
    saved <- read_text(rp("specs", input$spec_file))
    if (!identical(trimws(saved), trimws(input$spec_text))) { showNotification("Save the spec first: the run uses the saved file.", type = "warning"); return() }
    s <- check_spec_text(saved); spec_status(s)
    if (!s$ok) return()
    run_job_id(start_job("run", c("run_pipeline.R", file.path("specs", input$spec_file)), input$spec_file))
  })
  output$run_job <- renderUI({
    tick(); id <- run_job_id(); if (is.null(id)) return(NULL); j <- job_info(id)
    dir <- sub("^Run folder:\\s*", "", grep("^Run folder:", j$output, value = TRUE))
    tagList(h6(if (j$alive) sprintf("▶ running (%ds)", j$secs) else sprintf("finished, exit %s", j$exit)),
            pre_box(paste(j$output, collapse = "\n"), "220px"),
            if (length(dir)) actionButton("open_started", "Open run in the Runs tab", class = "btn-sm btn-primary"))
  })
  observeEvent(input$open_started, {
    j <- job_info(run_job_id()); dir <- trimws(sub("^Run folder:\\s*", "", grep("^Run folder:", j$output, value = TRUE)))
    if (length(dir)) { sel_run(normalizePath(rp(tail(dir, 1)), winslash = "/")); nav_select("nav", "Runs") }
  })

  # ---------------- evaluate ----------------
  observe({ if (!nzchar(isolate(input$score_label))) updateTextInput(session, "score_label", value = git_head()) })
  launch_eval <- function(kind, args, label) {
    if (any_alive(EVAL_KINDS)) { showNotification("An evaluation job is still running.", type = "warning"); return() }
    eval_job_id(start_job(kind, args, label)); nav_select("eval_tabs", "Output")
  }
  observeEvent(input$job_lint, launch_eval("lint", "framework/lint_skills.R", "lint"))
  observeEvent(input$job_req, launch_eval("requirements", "framework/check_requirements.R", "requirements"))
  observeEvent(input$job_arch, launch_eval("architecture", "framework/check_architecture.R", "architecture"))
  observeEvent(input$job_probes, launch_eval("probes", "tests/run_adversarial.R", "probes"))
  observeEvent(input$job_score, launch_eval("score", c("evals/score.R", paste0("--label=", input$score_label)), input$score_label))
  output$eval_job <- renderUI({
    tick(); id <- eval_job_id() %||% jobs_of(EVAL_KINDS)[1]
    if (is.na(id) || is.null(id)) return(p(class = "text-body-secondary", "Run a check on the left; its output appears here."))
    j <- job_info(id)
    tagList(h6(j$kind, " — ", if (j$alive) badge("running", sprintf("running %ds", j$secs))
               else badge(if (identical(j$exit, 0L)) "passed" else "failed", sprintf("exit %s", j$exit))),
            pre_box(paste(j$output, collapse = "\n"), "560px"))
  })
  output$scoreboard <- renderUI({ tick(); div(class = "markdown-body", HTML(md_html(read_text(rp("evals", "scoreboard.md"))))) })
  output$calibration <- renderUI(div(class = "markdown-body", HTML(md_html(read_text(rp("evals", "calibration.md"))))))
  hist <- reactivePoll(3000, session, function() mtime(rp("evals", "scoreboard_history.csv")), function() read_csv_safe(rp("evals", "scoreboard_history.csv")))
  hist_sum <- reactive({
    h <- hist(); req(h, nrow(h))
    h$passed <- as.logical(h$passed); h$label[is.na(h$label)] <- ""
    a <- do.call(rbind, lapply(split(h, h$time), function(x) data.frame(time = x$time[1], label = x$label[1],
      passed = sum(x$passed), of = nrow(x),
      failing = paste(paste(x$case, x$criterion, sep = ": ")[!x$passed], collapse = "; "))))
    a[order(a$time), ]
  })
  output$history_plot <- renderPlot({
    a <- hist_sum(); par(mar = c(4, 4, 1, 1))
    plot(seq_len(nrow(a)), a$passed, type = "b", pch = 19, ylim = c(0, max(a$of)), xaxt = "n", xlab = "evaluation", ylab = "criteria passed")
    lines(seq_len(nrow(a)), a$of, lty = 2, col = "grey50"); axis(1, at = seq_len(nrow(a)))
  })
  output$history_table <- renderDT(datatable(hist_sum()[nrow(hist_sum()):1, ], rownames = FALSE, class = "compact", options = list(pageLength = 10, dom = "tip")))
  output$baseline_info <- renderUI({
    tick(); b <- read_json_safe(rp("evals", "baseline.json"))
    tagList(if (is.null(b)) p(class = "small", "No baseline accepted yet, so regressions are not checked.")
            else p(class = "small", sprintf("Accepted %s by %s (%s).", b$accepted_at, b$accepted_by, b$label %||% "")),
            p(class = "small text-body-secondary", "Promoting a new baseline is human-only, in your terminal:"),
            copy_box(human_cmd('evals/score.R --promote --by "Your Name" --label="what changed"')))
  })

  # ---------------- skills ----------------
  skill_dir <- reactive(rp("skills", input$skill))
  code_html <- function(f) if (file.exists(f)) pre_box(read_text(f), "70vh") else p(class = "text-body-secondary", "(no file)")
  # ---------------- knowledge ----------------
  ledger <- reactivePoll(3000, session, function() mtime(rp("knowledge", "ledger.jsonl")), ledger_entries)
  output$ledger <- renderUI({
    l <- ledger()
    if (!length(l)) return(p(class = "text-body-secondary", "Empty: no completed analysis has stated a hypothesis yet. Add a ",
                             code("hypothesis:"), " block to a spec (see the commented example in ", code("specs/example_outbreak.yaml"), ")."))
    g <- function(x, ...) { v <- x; for (k in c(...)) v <- v[[k]] %||% NULL; if (is.null(v)) "" else paste(format(unlist(v)), collapse = ", ") }
    df_table(do.call(rbind, lapply(l, function(x) data.frame(
      seq = g(x, "seq"), recorded = substr(g(x, "recorded"), 1, 16), run = g(x, "run_id"),
      hypothesis = paste0(g(x, "hypothesis", "id"), "@", g(x, "hypothesis", "version")),
      statement = g(x, "hypothesis", "statement"), r = g(x, "estimate", "estimate"),
      lower = g(x, "estimate", "lower"), upper = g(x, "estimate", "upper"), drift = g(x, "drift"),
      outcome = g(x, "outcome")))))
  })
  output$theory <- renderUI({
    tick(); t <- read_text(rp("knowledge", "THEORY.md"))
    tagList(if (nzchar(t)) div(class = "markdown-body", HTML(md_html(t))) else p(class = "text-body-secondary", "Not written yet."),
            p(class = "small text-body-secondary mt-2", "Updating the theory writes to the protected knowledge/ folder; run it yourself:"),
            copy_box(human_cmd("framework/learn.R status")))
  })

  output$skill_md <- renderUI({ tick(); md <- read_text(file.path(skill_dir(), "SKILL.md")); md <- sub("(?s)^---.*?---\\s*", "", md, perl = TRUE)
    div(class = "markdown-body", HTML(md_html(md))) })
  output$skill_run <- renderUI({ tick(); code_html(file.path(skill_dir(), "scripts", "run.R")) })
  output$skill_validate <- renderUI(tagList(p(class = "small text-body-secondary", "Validators are protected: only the team changes them."),
                                            code_html(file.path(skill_dir(), "scripts", "validate.R"))))
  output$skill_diff <- renderUI({ tick(); base <- git_base()
    d <- git("diff", base, "--", paste0("skills/", input$skill))
    tagList(p(class = "small text-body-secondary", "Changes against ", code(base), " (committed and uncommitted)."),
            if (nzchar(d)) pre_box(d, "70vh") else p("No changes."))
  })
  output$skill_log <- renderUI(pre_box(git("log", "--format=%h %ad %an  %s", "--date=short", "-n", "30", "--", paste0("skills/", input$skill)), "70vh"))
  output$git_info <- renderUI({ tick(); div(class = "small", "Branch ", code(git_branch()), br(), "HEAD ", code(git_head())) })

  # ---------------- notes ----------------
  notes_df <- reactive({
    n <- notes()
    n <- switch(input$notes_filter, active = Filter(function(x) x$status %in% c("open", "in_progress"), n),
                done = Filter(function(x) x$status %in% c("done", "wontfix"), n), n)
    if (!length(n)) return(data.frame(id = character(), created = character(), status = character(), kind = character(), target = character(), note = character()))
    data.frame(id = vapply(n, `[[`, "", "id"), created = sub("T", " ", vapply(n, `[[`, "", "created")),
               status = vapply(n, `[[`, "", "status"), kind = vapply(n, `[[`, "", "kind"),
               target = vapply(n, note_target, ""), note = vapply(n, function(x) substr(x$text, 1, 120), ""))
  })
  output$notes_table <- renderDT(datatable(notes_df(), rownames = FALSE, selection = "single", class = "compact stripe",
                                           options = list(pageLength = 15, dom = "tip", columnDefs = list(list(visible = FALSE, targets = 0)))))
  sel_note <- reactive({ i <- input$notes_table_rows_selected; df <- notes_df(); if (!length(i) || i > nrow(df)) NULL else df$id[i] })
  output$note_detail <- renderUI({
    id <- sel_note()
    if (is.null(id)) return(tagList(p(class = "text-body-secondary", "Select a note."),
      h6("How the loop works"), tags$ol(class = "small",
        tags$li("Leave notes on runs, stages, checks or skills (buttons on each page)."),
        tags$li("Tell Claude: ", em("handle the dashboard notes"), "."),
        tags$li("Claude fixes the spec, a stage's run.R or SKILL.md on a branch, reruns lint, probes and the evaluation, and answers each note here."),
        tags$li("Check the result (Evaluate → History, Skills → Changes, a new run), then mark the note done or reopen it."))))
    n <- read_json_safe(file.path(NOTE_DIR, paste0(id, ".json")))
    tagList(div(badge(if (n$status == "done") "passed" else "paused", n$status), " ", strong(n$kind), " · ", n$created),
      p(class = "small text-body-secondary", note_target(n)),
      div(class = "border rounded p-2 mb-2", style = "white-space:pre-wrap", n$text),
      if (nzchar(n$response %||% "")) div(class = "border border-success rounded p-2 mb-2", strong("Claude: "), div(style = "white-space:pre-wrap", n$response),
        if (length(n$changed_files)) div(class = "small mt-1", "Changed: ", lapply(unlist(n$changed_files), function(f) tagList(code(f), " ")))),
      if (!is.null(n$target$run_id)) actionButton("note_open_run", "Open run", class = "btn-sm"),
      div(class = "d-flex gap-2 mt-2", lapply(setdiff(NOTE_STATUSES, n$status), function(s)
        actionButton(paste0("ns_", s), paste("Mark", gsub("_", " ", s)), class = "btn-sm btn-outline-secondary"))))
  })
  for (s in NOTE_STATUSES) local({ st <- s; observeEvent(input[[paste0("ns_", st)]], { req(sel_note()); set_note_status(sel_note(), st) }) })
  observeEvent(input$note_open_run, {
    n <- read_json_safe(file.path(NOTE_DIR, paste0(sel_note(), ".json")))
    d <- run_dirs(TRUE); d <- d[basename(d) == n$target$run_id]
    if (length(d)) { sel_run(d[1]); nav_select("nav", "Runs") }
  })
}

shinyApp(ui, server)
