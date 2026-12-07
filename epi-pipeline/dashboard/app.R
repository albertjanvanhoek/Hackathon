# epi-pipeline dashboard. One path through an analysis, in five steps:
#   1 Question  what you want to know (the PECO question and your hypothesis); ends with the protocol approval
#   2 Data      your linelist and how its columns map; ends with the cleaning approval
#   3 Run       the pipeline's stages, each checked; the model approval is the last stop
#   4 Results   what it found
#   5 Learn     what it adds to what was known (the knowledge ledger), and the next analysis
# The progress bar shows where you are; "What's next" names the one thing that is yours to do.
# Workshop (top menu): evaluations, skills, knowledge and review notes, for improving the pipeline.
#
#   cd epi-pipeline
#   Rscript dashboard/start.R            # http://127.0.0.1:8787
#
# Approvals stay human-only: an Approve button behind the PIN the human chose in their terminal when
# starting the dashboard (dashboard/start.R, framework/approval.R), or framework/approve.R in a terminal.

suppressPackageStartupMessages({ library(shiny); library(bslib); library(DT) })
ROOT <- normalizePath(Sys.getenv("EPI_ROOT", ".."), winslash = "/")
source(file.path(ROOT, "dashboard", "helpers.R"), local = TRUE)
source(file.path(ROOT, "dashboard", "interview.R"), local = TRUE)   # the question conversation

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
pick_js <- function(input_id, value) sprintf("Shiny.setInputValue('%s', %s, {priority: 'event'}); return false;", input_id, toJSON(value, auto_unbox = TRUE))

# a checklist of protocol or data items: green when pinned down
checklist <- function(items) tags$table(class = "table table-sm mb-0", tags$tbody(lapply(items, function(it) {
  mark <- if (it$ok) span(class = "text-success", "✓") else if (isTRUE(it$optional)) span(class = "text-body-tertiary", "○") else span(class = "text-warning", "●")
  tags$tr(tags$td(style = "width:1.5rem", mark), tags$th(class = "fw-normal text-nowrap pe-3", style = "width:12rem", it$label,
                                                      if (isTRUE(it$optional)) span(class = "small text-body-secondary", " (optional)")),
          tags$td(class = if (!it$ok) "text-body-secondary", if (it$ok || isTRUE(it$optional)) it$value else "not filled in yet"))
})))
keep_or <- function(x, default) if (is.null(x) || !nzchar(x)) default else x
missing_labels <- function(items) vapply(Filter(function(it) !it$ok && !isTRUE(it$optional), items), `[[`, "", "label")

PHASE_STATE_TEXT <- c(done = "done", your_turn = "your turn", failed = "stopped", active = "in progress", ready = "ready", todo = "not yet")
PHASE_STATE_CLASS <- c(done = "ph-done", your_turn = "ph-turn", failed = "ph-failed", active = "ph-active", ready = "ph-ready", todo = "ph-todo")

# ======================================================================================
ui <- page_navbar(
  title = "epi-pipeline", id = "nav", theme = bs_theme(version = 5, preset = "shiny"), fillable = FALSE,
  header = tags$head(
    tags$script(HTML("document.addEventListener('keydown', function(e) { if (e.target.id === 'chat_msg' && e.key === 'Enter' && (e.ctrlKey || e.metaKey)) { e.preventDefault(); Shiny.setInputValue('chat_msg', e.target.value); setTimeout(function() { document.getElementById('chat_send').click(); }, 50); } });")),
    tags$style(HTML("
    .run-item{cursor:pointer} .run-item.active{background:var(--bs-primary-bg-subtle);color:inherit;border-color:var(--bs-border-color)}
    .phase{flex:1 1 0;min-width:0;cursor:pointer;color:inherit;border:1px solid var(--bs-border-color);border-radius:.5rem;padding:.5rem .75rem;text-decoration:none}
    .phase .ph-name{font-weight:500} .phase .ph-state{font-size:.8rem}
    .phase.ph-done{border-color:var(--bs-success-border-subtle)} .phase.ph-done .ph-state{color:var(--bs-success-text-emphasis)}
    .phase.ph-turn{border-color:var(--bs-warning);background:var(--bs-warning-bg-subtle)} .phase.ph-turn .ph-state{color:var(--bs-warning-text-emphasis);font-weight:500}
    .phase.ph-failed{border-color:var(--bs-danger);background:var(--bs-danger-bg-subtle)} .phase.ph-failed .ph-state{color:var(--bs-danger-text-emphasis)}
    .phase.ph-active .ph-state{color:var(--bs-primary-text-emphasis)} .phase.ph-ready .ph-state{color:var(--bs-success-text-emphasis)}
    .phase.ph-todo{color:var(--bs-tertiary-color)} .phase.ph-locked{cursor:default}
    .phase.ph-view{box-shadow:inset 0 -3px 0 var(--bs-primary)}
    .stage-pill{cursor:pointer}
    .next-box{border-left:4px solid var(--bs-secondary);border-radius:0;padding:.75rem 1rem;background:var(--bs-tertiary-bg);margin-bottom:1rem}
    .next-box.next-turn{border-left-color:var(--bs-warning);background:var(--bs-warning-bg-subtle)}
    .next-box.next-failed{border-left-color:var(--bs-danger);background:var(--bs-danger-bg-subtle)}
    .next-box.next-busy{border-left-color:var(--bs-primary);background:var(--bs-primary-bg-subtle)}
    .next-box.next-done{border-left-color:var(--bs-success);background:var(--bs-success-bg-subtle)}
    #spec_text{font-family:var(--bs-font-monospace);font-size:.8rem}
    .chat{max-height:420px;overflow-y:auto;border:1px solid var(--bs-border-color);border-radius:.5rem;padding:.6rem;margin-bottom:.5rem;background:var(--bs-tertiary-bg)}
    .msg{padding:.45rem .7rem;border-radius:.6rem;margin:.3rem 0;max-width:88%;font-size:.9rem;white-space:pre-wrap}
    .msg-claude{background:var(--bs-body-bg);border:1px solid var(--bs-border-color)}
    .msg-human{background:#dbe9ff;margin-left:auto}
    .msg-system{font-size:.8rem;color:var(--bs-secondary-color);text-align:center;max-width:100%}
    .readback{border:2px solid #f0ad4e;border-radius:.6rem;padding:.7rem;margin-bottom:.6rem;background:#fff8ec}
    .markdown-body table{font-size:.85rem} .markdown-body img{max-width:900px;width:100%}"))),

  nav_panel("Analysis",
    layout_sidebar(
      sidebar = sidebar(width = 320, title = "Your analyses",
        actionButton("new_analysis", "Start a new analysis", class = "btn-sm btn-primary w-100"),
        uiOutput("run_list"),
        checkboxInput("show_evals", "Show test runs (evaluation cases)", FALSE)),
      uiOutput("analysis_header"),
      uiOutput("phase_bar"),
      uiOutput("whats_next"),
      navset_hidden(id = "main",
        # ---- a new analysis: Question and Data are filled in here, then the run starts ----
        nav_panel_hidden("new",
          navset_hidden(id = "new_step",
            nav_panel_hidden("question",
              card(card_header("Your research question"),
                p(class = "small text-body-secondary mb-2",
                  "Before anything runs, the question has to be precise: who it is about, what is counted, over which period, ",
                  "and how the answer is measured. If you expect a particular answer, state it now as a hypothesis, before you see the data. ",
                  "Claude asks you one thing at a time and keeps the protocol on the right up to date; it does not see your data."),
                layout_columns(col_widths = c(6, 6),
                  selectInput("spec_file", "Spec (the file that holds the question and the analysis choices)", choices = NULL, width = "100%"),
                  div(class = "pt-4 d-flex gap-2 flex-wrap",
                    actionButton("spec_new", "Start a new spec", class = "btn-sm"))),
                layout_columns(col_widths = c(7, 5),
                  div(h6("Talk it through with Claude"),
                    uiOutput("chat_log"),
                    uiOutput("chat_readback"),
                    textAreaInput("chat_msg", NULL, rows = 3, width = "100%", placeholder = "Type your answer… (Ctrl+Enter sends)"),
                    div(class = "d-flex gap-2 align-items-center",
                      actionButton("chat_send", "Send", class = "btn-sm btn-primary"), uiOutput("chat_status", inline = TRUE))),
                  uiOutput("q_checklist")))),
            nav_panel_hidden("data",
              card(card_header("Your data"),
                p(class = "small text-body-secondary mb-2", "A raw linelist (CSV). Uploaded files go to ", code("data/raw/"),
                  ", are never edited, and are not committed to git."),
                layout_columns(col_widths = c(5, 7),
                  tagList(
                    fileInput("upload", NULL, accept = ".csv", buttonLabel = "Upload CSV…", width = "100%"),
                    selectInput("data_file", "Data file", choices = NULL, width = "100%"),
                    textInput("cutoff_in", "Data cutoff date (the day the data were extracted)", placeholder = "YYYY-MM-DD", width = "100%"),
                    actionButton("use_data", "Use this file in the spec", class = "btn-sm mb-2"),
                    uiOutput("data_info")),
                  uiOutput("d_checklist")),
                DTOutput("data_preview")))),
          accordion(id = "spec_acc", open = FALSE, class = "mb-3",
            accordion_panel("Spec file (advanced): the question and every choice, as text", value = "spec",
              p(class = "small text-body-secondary", "Edits here update the checklists above when you press Check. ",
                "See ", code("skills/epi-pipeline/SKILL.md"), " (Mode 1) for every field."),
              textAreaInput("spec_text", NULL, rows = 22, width = "100%"),
              div(class = "d-flex gap-2",
                actionButton("spec_check", "Check", class = "btn-sm btn-outline-primary"),
                actionButton("spec_save", "Save", class = "btn-sm btn-outline-primary")),
              uiOutput("spec_result"))),
          uiOutput("run_job")),
        # ---- an existing run ----
        nav_panel_hidden("run", uiOutput("run_step"))))),

  nav_menu("Workshop",
    nav_panel("Evaluate",
      layout_columns(col_widths = c(4, 8),
        card(card_header("Run checks"),
          p(class = "small text-body-secondary", "For improving the pipeline (Mode 2 of the orchestrator skill): run these after every change."),
          actionButton("job_lint", "Lint skills and theories (seconds)", class = "btn-sm mb-2 w-100"),
          actionButton("job_req", "Z3: requirements traced (seconds)", class = "btn-sm mb-2 w-100"),
          actionButton("job_arch", "Z3: architecture model (seconds)", class = "btn-sm mb-2 w-100"),
          textInput("score_label", "Label for this evaluation", ""),
          actionButton("job_score", "Score evaluation cases (~1 min)", class = "btn-sm btn-primary mb-2 w-100"),
          actionButton("job_probes", "Adversarial probes (~1 hour on Windows)", class = "btn-sm mb-2 w-100"),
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
        card(card_header("Hypotheses tested so far (knowledge/ledger.jsonl)"), uiOutput("ledger_ws")),
        card(card_header("Current theory (knowledge/THEORY.md)"), uiOutput("theory_ws")))),
    nav_panel("Notes", value = "Notes",
      layout_columns(col_widths = c(7, 5),
        card(card_header(div(class = "d-flex justify-content-between align-items-center",
               "Review notes", div(class = "d-flex gap-2",
                 selectInput("notes_filter", NULL, c("open + in progress" = "active", "all" = "all", "done" = "done"), width = "180px"),
                 actionButton("note_general", "New note", class = "btn-sm")))),
          DTOutput("notes_table")),
        card(card_header("Note"), uiOutput("note_detail"))))),
  nav_spacer(),
  nav_item(uiOutput("live_badge", inline = TRUE)),
  nav_item(uiOutput("notes_badge", inline = TRUE))
)

# ======================================================================================
server <- function(input, output, session) {
  sel_run <- reactiveVal(NULL)          # NULL = a new analysis
  phase_view <- reactiveVal("question") # the step shown
  stage_view <- reactiveVal(NULL)       # the stage shown in the Run step
  run_job_id <- reactiveVal(NULL); eval_job_id <- reactiveVal(NULL)
  tick <- reactiveTimer(1500)

  runs <- reactivePoll(1500, session, function() runs_signature(isTRUE(input$show_evals)),
                       function() list_runs(isTRUE(input$show_evals)))
  notes <- reactivePoll(2000, session, notes_signature, list_notes)
  mode <- reactive(if (is.null(sel_run())) "new" else "run")

  output$live_badge <- renderUI({
    r <- runs(); n <- sum(vapply(r, function(x) x$status == "running", TRUE))
    if (n) span(class = "badge text-bg-primary", sprintf("%d running", n)) else NULL
  })
  output$notes_badge <- renderUI({
    n <- sum(vapply(notes(), function(x) x$status %in% c("open", "in_progress"), TRUE))
    if (n) actionLink("goto_notes", span(class = "badge text-bg-warning", sprintf("%d open note%s", n, if (n > 1) "s" else ""))) else NULL
  })
  observeEvent(input$goto_notes, nav_select("nav", "Notes"))

  # ---------------- run list ----------------
  started <- reactiveVal(FALSE)
  observe({ r <- runs(); if (!isolate(started())) { started(TRUE); if (length(r)) sel_run(r[[1]]$dir) } })
  observeEvent(input$run_pick, { sel_run(input$run_pick); stage_view(NULL) })
  observeEvent(input$new_analysis, { sel_run(NULL); phase_view("question") })
  list_status <- function(x) {
    switch(x$status,
      paused = if (isTRUE(x$stale)) list("ph-todo", "out of date: start it again")
               else if (isTRUE(x$approved)) list("ph-ready", "approved: ready to continue")
               else list("ph-turn", sprintf("waiting for you: approve the %s", STAGE_PLAIN[[x$paused_at]] %||% x$paused_at)),
      running = list("ph-active", "running"),
      completed = list("ph-done", paste0("finished", if (nzchar(x$hypothesis)) paste(" · hypothesis", x$hypothesis) else "")),
      list("ph-failed", paste("stopped:", x$status)))
  }
  output$run_list <- renderUI({
    r <- runs(); old <- older_runs()
    hidden <- if (old) p(class = "small text-body-secondary mt-2", sprintf("%d run(s) from an older pipeline version not shown.", old))
    if (!length(r)) return(tagList(p(class = "text-body-secondary small", "No analyses yet."), hidden))
    tagList(div(class = "list-group small", lapply(r, function(x) {
      s <- list_status(x)
      a(class = paste("list-group-item list-group-item-action run-item", if (identical(sel_run(), x$dir)) "active"),
        href = "#", onclick = pick_js("run_pick", x$dir),
        div(class = "text-truncate fw-medium", title = x$title, x$title),
        div(class = "d-flex justify-content-between text-body-secondary",
            span(sub("T", " ", substr(x$created, 1, 16)), if (x$evaluation) " · test"),
            span(class = paste("phase", s[[1]]), style = "border:0;padding:0;background:none", span(class = "ph-state", s[[2]]))))
    })), hidden)
  })

  # ---------------- selected run ----------------
  run <- reactivePoll(1000, session,
    function() { d <- sel_run(); if (is.null(d)) "" else paste(d, mtime(file.path(d, "log.jsonl")),
                 mtime(file.path(d, "run_status.json")), length(list.files(file.path(d, "approvals")))) },
    function() {
      d <- sel_run(); if (is.null(d) || !dir.exists(d)) return(NULL)
      ev <- read_events(d); status <- run_state(d, ev); stages <- stage_states(d)
      m <- read_json_safe(file.path(d, "manifest.json"))
      list(dir = d, id = basename(d), manifest = m, stale = is_stale(d, m),
           spec = tryCatch(read_yaml(file.path(d, "input", "spec.yaml")), error = function(e) list()),
           status_file = read_json_safe(file.path(d, "run_status.json")), status = status,
           events = ev, stages = stages, phases = run_phases(stages, status),
           results = read_json_safe(file.path(d, "05_report", "results.json")))
    })

  # follow the run: when the step that needs attention changes, show it
  followed <- reactiveVal("")
  observe({
    r <- run(); if (is.null(r)) return()
    key <- paste(r$dir, current_phase(r$phases), r$status)
    if (!identical(key, isolate(followed()))) { followed(key); phase_view(current_phase(r$phases)); stage_view(NULL) }
  })
  observeEvent(input$phase_pick, {
    if (mode() == "new" && !(input$phase_pick %in% c("question", "data"))) return()
    phase_view(input$phase_pick)
  })
  observeEvent(input$stage_pick, stage_view(input$stage_pick))
  observe({ nav_select("main", mode()) })
  observe({ if (mode() == "new" && phase_view() %in% c("question", "data")) nav_select("new_step", phase_view()) })

  # ---------------- header, progress bar, what's next ----------------
  output$analysis_header <- renderUI({
    if (mode() == "new") return(div(class = "mb-2", h4(class = "mb-0", "New analysis"),
      div(class = "small text-body-secondary", "Pin down the question, then the data. Nothing runs until you start it.")))
    r <- run(); req(r); m <- r$manifest
    div(class = "d-flex justify-content-between align-items-start mb-2",
      div(h4(class = "mb-0", txt(r$spec$analysis$question %||% r$id)),
          div(class = "small text-body-secondary", if (identical(m$mode, "evaluation")) "test run · ",
              "started ", sub("T", " ", substr(m$created, 1, 16)), " · data ", code(basename(m$raw_source %||% "")), " · ", code(r$id))),
      actionButton("note_run", "Leave a note for Claude", class = "btn-sm"))
  })

  new_states <- reactive({
    s <- spec_now()
    qi <- question_items(s); di <- data_items(s)
    q_ok <- !length(missing_labels(qi)) && !awaiting_confirmation(); d_ok <- !length(missing_labels(di)) && isTRUE(spec_check_now()$ok)
    c(question = if (q_ok) "done" else "active", data = if (d_ok) "done" else if (q_ok) "active" else "todo",
      run = "todo", results = "todo", learn = "todo")
  })

  output$phase_bar <- renderUI({
    states <- if (mode() == "new") new_states() else { r <- run(); req(r); r$phases }
    view <- phase_view()
    div(class = "d-flex gap-2 mb-3", lapply(seq_along(PHASES), function(i) {
      p <- names(PHASES)[i]; st <- states[[p]]
      locked <- mode() == "new" && !(p %in% c("question", "data"))
      a(class = paste("phase", PHASE_STATE_CLASS[[st]], if (p == view) "ph-view", if (locked) "ph-locked"), href = "#",
        onclick = if (locked) "return false;" else pick_js("phase_pick", p),
        div(class = "ph-name", sprintf("%d  %s", i, PHASES[[p]]), if (st == "done") span(class = "text-success", " ✓")),
        div(class = "ph-state", PHASE_STATE_TEXT[[st]]))
    }))
  })

  next_box <- function(kind, title, ...) div(class = paste("next-box", paste0("next-", kind)),
    div(class = "fw-medium mb-1", span(class = "text-body-secondary small me-1", "What's next:"), title), ...)

  output$whats_next <- renderUI({
    if (mode() == "new") {
      s <- spec_now(); qm <- missing_labels(question_items(s)); dm <- missing_labels(data_items(s))
      chk <- spec_check_now()
      if (is.null(input$spec_file) || !nzchar(input$spec_file)) return(next_box("turn", "Choose a spec, or start a new one."))
      d <- dlg()
      if (!is_example() && !is.null(d) && identical(d$stage, "readback") && is.null(d$confirmed)) return(next_box("turn",
        "Read Claude's summary of your question (left). If it is what you mean, confirm it; if not, say what to change.",
        div(class = "small", "Confirming writes the question into your spec. You approve it once more, bound to the exact protocol, after the run's first stage.")))
      if (length(qm)) return(next_box("turn", "Talk your question through with Claude (left).",
        div(class = "small", "Still open: ", paste(qm, collapse = ", "), ". Claude asks one thing at a time. ",
            "You can also edit the spec file below (open ", em("Spec file"), ").")))
      if (awaiting_confirmation()) return(next_box("turn", "Ask Claude for the read-back of your question, then confirm it.",
        div(class = "small", "Type for example: ", em("please read it back to me"), ".")))
      if (phase_view() == "question") return(next_box("turn", "The question is complete. Read it once more, then go to the data.",
        actionButton("goto_data", "Go to step 2: Data", class = "btn-sm btn-primary mt-1")))
      if (length(dm)) return(next_box("turn", "Complete the data step.",
        div(class = "small", "Still open: ", paste(dm, collapse = ", "), ". Choose your file and press ", em("Use this file in the spec"), ".")))
      if (!isTRUE(chk$ok)) return(next_box("failed", "The spec has problems to fix first.",
        tags$ul(class = "small mb-0", lapply(chk$errors, tags$li))))
      return(next_box("turn", "Everything is pinned down. Start the run.",
        div(class = "small mb-1", "The pipeline stops after the research question, after cleaning and after the model, so you can review each."),
        actionButton("run_start", "Start the run", class = "btn-sm btn-primary")))
    }
    r <- run(); req(r); st <- r$status_file
    if (r$status == "running") {
      cur <- Filter(function(s) s$state == "running", r$stages)
      return(next_box("busy", sprintf("Nothing for you right now: the pipeline is working on the %s.",
                                      if (length(cur)) STAGE_PLAIN[[cur[[1]]$stage]] else "next stage"),
                      div(class = "small", "This page updates by itself.")))
    }
    if (r$status == "paused" && isTRUE(r$stale)) return(next_box("failed",
      "This run is out of date: the pipeline's code changed after it started, so it can no longer be approved.",
      div(class = "small mb-1", "Approvals are bound to the exact code that produced what you review. Start the same analysis again."),
      actionButton("run_again", "Start this analysis again", class = "btn-sm btn-primary")))
    if (r$status == "paused") {
      stage <- tail(unlist(st$completed_stages), 1)
      approved <- file.exists(file.path(r$dir, "approvals", paste0(stage, ".json")))
      if (approved) return(next_box("turn", sprintf("You approved the %s. Continue the run.", STAGE_PLAIN[[stage]]),
        actionButton("run_resume", "Continue the run", class = "btn-sm btn-primary mt-1")))
      rel <- sub(paste0("^", ROOT, "/"), "", normalizePath(r$dir, winslash = "/"))
      ph <- phase_of_stage(stage)
      review <- if (phase_view() != ph) actionLink("goto_review", sprintf("Show what to review (step %d: %s)", match(ph, names(PHASES)), PHASES[[ph]]))
      terminal_way <- tagList(
        copy_box(human_cmd(sprintf('framework/approve.R %s %s --by "Your Name"', rel, stage))),
        div(class = "small text-body-secondary", "Replace ", code("Your Name"), " inside the quotes. It then asks you to type the word ",
            code(stage), ". After that, this page offers a button to continue the run."))
      pin_tries(); pin <- pin_state()
      if (pin == "on") return(next_box("turn", sprintf("Your turn: review %s, then approve it.", CHECKPOINT_WHAT[[stage]]),
        review,
        div(class = "mt-2", actionButton("approve_open", sprintf("Approve the %s…", STAGE_PLAIN[[stage]]), class = "btn-sm btn-primary"),
            span(class = "small text-body-secondary ms-2", "asks for the PIN you chose when you started the dashboard; the run then continues by itself"))))
      return(next_box("turn", sprintf("Your turn: review %s, then approve it.", CHECKPOINT_WHAT[[stage]]),
        review,
        div(class = "small mt-2", if (pin == "locked") tagList(strong("Approving here is locked"), " after five wrong PINs (restart the dashboard to unlock). ")
            else tagList("To approve with a button here, start the dashboard yourself from PowerShell and choose a PIN ",
                         "(stop the dashboard that is running now first):", copy_box(human_cmd("dashboard/start.R"))),
            "Or approve in your own terminal (PowerShell) with this command:"),
        terminal_way))
    }
    if (r$status == "completed") {
      if (phase_view() != "learn") return(next_box("done", "Finished. Read what it found, then see what it adds to what you knew.",
        actionButton("goto_learn", "Go to step 5: Learn", class = "btn-sm mt-1")))
      return(next_box("done", "Test again, or revise your hypothesis: start a new analysis based on this one.",
        actionButton("based_on", "New analysis based on this one", class = "btn-sm btn-primary mt-1")))
    }
    failed <- Filter(function(s) s$state %in% c("failed", "interrupted"), r$stages)
    next_box("failed", sprintf("The run stopped%s.", if (length(failed)) paste(" at the", STAGE_PLAIN[[failed[[1]]$stage]]) else ""),
      p(class = "small mb-1", st$message %||% ""),
      div(class = "small", "Leave a note for Claude describing what you expected, or fix the spec and start a new analysis."))
  })
  observeEvent(input$goto_data, phase_view("data"))
  observeEvent(input$goto_learn, phase_view("learn"))
  observeEvent(input$goto_review, { r <- run(); req(r); phase_view(phase_of_stage(tail(unlist(r$status_file$completed_stages), 1))) })

  # ---------------- the steps of an existing run ----------------
  output$run_step <- renderUI({
    r <- run(); req(r)
    switch(phase_view(),
      question = tagList(ui_question(r), ui_protocol(r)),
      data = ui_data(r),
      run = ui_run(r),
      results = ui_results(r),
      learn = ui_learn(r))
  })

  step_closed <- function(r, what) p(class = "text-body-secondary mt-3", sprintf("Not reached yet: %s.", what))

  ui_question <- function(r) {
    q <- read_json_safe(file.path(r$dir, "00_protocol", "question.json"))
    if (is.null(q)) return(card(card_header("Research question"), checklist(question_items(r$spec))))
    h <- q$hypothesis; hres <- r$results$hypothesis
    card(card_header("Research question (PECO), as it will be answered"),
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
      else p(class = "small text-body-secondary mb-0", "No hypothesis stated before the data: the analysis is descriptive."))
  }

  ui_protocol <- function(r) {
    d <- file.path(r$dir, "00_protocol"); q <- read_json_safe(file.path(d, "question.json")); md <- read_text(file.path(d, "protocol.md"))
    accordion(open = r$status == "paused" && identical(tail(unlist(r$status_file$completed_stages), 1), "protocol"),
      accordion_panel("The full protocol, the data dictionary and the checks", value = "protocol",
        stage_block(r, "protocol",
          if (nzchar(md)) div(class = "markdown-body border rounded p-3 mb-3", style = "max-height:60vh;overflow:auto", HTML(md_html(md))),
          if (!is.null(q$decision_rule)) tagList(h6("Decision rule (verdict → licensed claim)"),
            df_table(do.call(rbind, lapply(q$decision_rule, function(x) data.frame(verdict = x$verdict, condition = x$condition, licensed_claim = x$licensed_claim %||% ""))))),
          h6("Data dictionary"), DTOutput("tbl_dictionary"))))
  }

  ui_data <- function(r) {
    m <- r$manifest; d <- file.path(r$dir, "01_clean")
    rep <- read_json_safe(file.path(d, "cleaning_report.json"))
    tagList(
      card(card_header("Your data"),
        kv_table(list(file = m$raw_source, lines = m$raw_lines, `cutoff date` = r$spec$data$cutoff_date, md5 = m$raw_md5)),
        df_table(column_mapping(r$spec))),
      if (r$phases[["data"]] == "todo") step_closed(r, "the data are cleaned after the research question is approved") else
      stage_block(r, "clean",
        if (!is.null(rep)) layout_columns(col_widths = c(4, 4, 4),
          tagList(h6("Counts"), kv_table(rep)),
          tagList(h6("Flags by issue"), kv_table(rep$flags_by_issue)),
          tagList(h6("Transformations by rule"), kv_table(rep$transformations_by_rule))),
        h6("Flags (anomalies that need a decision)"), DTOutput("tbl_flags"),
        h6(class = "mt-3", "Ledger (every transformation)"), DTOutput("tbl_ledger")))
  }

  RUN_EXTRA <- c(proofs = "All proofs", log = "Log and provenance")
  ui_run <- function(r) {
    stg <- Filter(function(s) s$stage %in% PHASE_STAGES$run, r$stages)
    focus <- Filter(function(s) s$state %in% c("running", "awaiting approval", "failed", "interrupted"), stg)
    sv <- stage_view() %||% (if (length(focus)) focus[[1]]$stage else "analyse")
    tagList(
      div(class = "d-flex flex-wrap gap-2 mb-3", lapply(stg, function(s)
        a(href = "#", onclick = pick_js("stage_pick", s$stage),
          class = paste("stage-pill badge rounded-pill border text-decoration-none fw-normal fs-6",
                        if (s$stage == sv) "text-bg-dark" else switch(s$state, passed = , approved = "text-success border-success",
                          "awaiting approval" = "text-bg-warning", running = "text-bg-primary", failed = , interrupted = "text-bg-danger", "text-body-secondary")),
          paste(STATE_ICON[[s$state]] %||% "", STAGE_PLAIN[[s$stage]]), if (s$checkpoint) " ⚑")),
        span(class = "mx-1 text-body-tertiary", "|"),
        lapply(names(RUN_EXTRA), function(k) a(href = "#", onclick = pick_js("stage_pick", k),
          class = paste("stage-pill badge rounded-pill border text-decoration-none fw-normal fs-6", if (k == sv) "text-bg-dark" else "text-body-secondary"),
          RUN_EXTRA[[k]]))),
      p(class = "small text-body-secondary", "⚑ = the run stops here for your review. Every stage is checked by its validator, by Z3 proofs and, ",
        "where defined, by OWL/SHACL shapes; the chips show each check."),
      switch(sv, proofs = ui_proofs(r), log = ui_log(r), analyse = ui_analyse(r), model = ui_model(r),
             visualise = ui_visualise(r), report = ui_report(r), package = ui_package(r)))
  }

  ui_results <- function(r) {
    res <- r$results
    if (is.null(res)) return(step_closed(r, "the results appear when the run has finished"))
    est <- do.call(rbind, lapply(res$estimates, as.data.frame))
    tagList(
      card(card_header(div("What it found  ", badge(if (res$verdict == "uncertain_observation") "paused" else "passed", res$verdict))),
        h5(res$headline), p(res$interpretation), p(class = "small text-body-secondary", "Estimand: ", res$estimand),
        df_table(est[, c("parameter", "estimate", "lower", "upper", "unit")]),
        if (isTRUE(res$hypothesis$present)) div(class = "border rounded p-2", "Your hypothesis: ",
          badge(switch(res$hypothesis$outcome, supported = "passed", contradicted = "failed", "paused"), res$hypothesis$outcome), " ",
          res$hypothesis$outcome_text %||% "")),
      layout_columns(col_widths = c(6, 6),
        img_or_none(r$dir, "04_visualise/epicurve.png", "epicurve"),
        img_or_none(r$dir, "04_visualise/growth_fit.png", "growth fit")),
      accordion(open = FALSE,
        accordion_panel("The full report", { html <- report_html(r$dir); if (!is.null(html)) div(class = "markdown-body", HTML(html)) }),
        accordion_panel("The research package (RO-Crate) for sharing", ui_package_files(r))))
  }

  ui_learn <- function(r) {
    res <- r$results
    tagList(
      if (is.null(res)) step_closed(r, "this step opens when the run has finished") else
      card(card_header("What this run adds"),
        if (isTRUE(res$hypothesis$present)) tagList(
          p("Hypothesis ", strong(sprintf("%s (version %s)", res$hypothesis$id %||% "", res$hypothesis$version %||% "")), ": ",
            badge(switch(res$hypothesis$outcome, supported = "passed", contradicted = "failed", "paused"), res$hypothesis$outcome)),
          p(res$hypothesis$outcome_text %||% ""),
          p(class = "small text-body-secondary", if (identical(r$manifest$mode, "evaluation")) "This is a test run: it is not recorded in your knowledge ledger."
            else "The outcome is recorded in the knowledge ledger below. If it was contradicted, a revised hypothesis (version 2) must account for every earlier run."))
        else p("This analysis stated no hypothesis, so it adds an estimate but tests no expectation. ",
               "To test one, start a new analysis based on this one and state your hypothesis in step 1, before looking at these results again.")),
      layout_columns(col_widths = c(7, 5),
        card(card_header("Everything tested so far (knowledge ledger)"), ui_ledger()),
        card(card_header("Current state of knowledge"), ui_theory())),
      card(card_header("Notes on this run"), ui_run_notes(r)))
  }

  stage_block <- function(r, stage, ...) {
    s <- r$stages[[match(stage, STAGES)]]
    logs <- file.path(r$dir, paste0(STAGE_DIR[[stage]], c("_run.log", "_validate.log", "_formal.log", "_semantic.log")))
    tagList(
      div(class = "d-flex justify-content-between align-items-center mb-2",
          div(badge(s$state, paste(STATE_ICON[[s$state]] %||% "", s$state)), " ", code(STAGE_SKILL[[stage]]),
              if (s$seconds > 0) span(class = "small text-body-secondary", sprintf(" · %.1fs", s$seconds)),
              span(class = "ms-2", lapply(names(s$steps), function(k) { st <- s$steps[[k]]; if (st == "n/a") return(NULL)
                span(class = paste0("badge rounded-pill border fw-normal me-1 ", switch(st, passed = "text-success border-success", failed = "text-bg-danger",
                       running = "text-bg-primary", off = "text-body-tertiary text-decoration-line-through", "text-body-secondary")),
                     title = paste(STEP_LABEL[[k]], st), STEP_LABEL[[k]]) }))),
          actionButton(paste0("note_stage_", stage), "Note on this stage", class = "btn-sm")),
      if (s$state == "pending") p(class = "text-body-secondary", "Not run yet.") else tagList(
        if (length(s$problems)) div(class = "alert alert-danger small", tags$ul(lapply(s$problems, tags$li))),
        ...,
        accordion(open = FALSE, class = "mt-3",
          accordion_panel("Checks: validator, Z3 proofs, OWL/SHACL",
            layout_columns(col_widths = c(6, 6),
              tagList(h6("Validator checks"), checks_table(validation(r$dir, stage))),
              tagList(h6("Z3 proof obligations"), formal_table(formal_result(r$dir, stage)),
                      if (length(stage_of_contract(stage)$semantic)) tagList(h6("OWL/SHACL checks"), semantic_table(semantic_result(r$dir, stage)))))),
          accordion_panel("Logs", lapply(logs[file.exists(logs)], function(f)
            tagList(div(class = "small text-body-secondary", basename(f)), pre_box(read_text(f), "160px")))))))
  }

  output$tbl_dictionary <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "00_protocol", "data_dictionary.csv"), colClasses = "character"); req(df); dt(df, 8) })
  output$tbl_flags <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "01_clean", "flags.csv"), colClasses = "character"); req(df); dt(df) })
  output$tbl_ledger <- renderDT({ r <- run(); req(r); df <- read_csv_safe(file.path(r$dir, "01_clean", "ledger.csv"), colClasses = "character"); req(df); dt(df) })

  ui_package_files <- function(r) {
    d <- file.path(r$dir, "06_package"); files <- if (dir.exists(d)) list.files(d, recursive = TRUE) else character()
    tagList(p(class = "small text-body-secondary", "A FAIR research object of the whole run: inputs, outputs, question, proofs and provenance. ",
              "Publishing or depositing it is your decision."),
      if (length(files)) tagList(h6(sprintf("Contents (%d files)", length(files))), pre_box(paste(files, collapse = "\n"), "260px"),
        p(class = "small", "Anyone can re-check the proofs from the package: ", code("sh 06_package/crate/formal/verify.sh"), " and ",
          code("sh 06_package/crate/semantic/verify.sh"), ".")))
  }
  ui_package <- function(r) stage_block(r, "package", ui_package_files(r))

  ui_proofs <- function(r) {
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
  }

  ui_analyse <- function(r) {
    d <- file.path(r$dir, "02_analyse"); sm <- read_json_safe(file.path(d, "summary.json"))
    stage_block(r, "analyse",
      if (!is.null(sm)) layout_columns(col_widths = c(4, 4, 4),
        tagList(h6("Summary"), kv_table(sm)), tagList(h6("By district"), kv_table(sm$by_district)),
        tagList(h6("By age band"), kv_table(sm$by_age_band), h6("By sex"), kv_table(sm$by_sex))),
      layout_columns(col_widths = c(6, 6),
        tagList(h6("Weekly incidence"), df_table(read_csv_safe(file.path(d, "incidence_weekly.csv")))),
        tagList(h6("Onset-date completeness by report week"), df_table(read_csv_safe(file.path(d, "completeness_weekly.csv"))))))
  }

  ui_model <- function(r) {
    d <- file.path(r$dir, "03_model"); mr <- read_json_safe(file.path(d, "model_report.json"))
    stage_block(r, "model",
      h6("Estimates"), df_table(read_csv_safe(file.path(d, "estimates.csv"))),
      if (!is.null(mr)) layout_columns(col_widths = c(6, 6),
        tagList(h6("Fit"), kv_table(mr), if (length(mr$warnings)) div(class = "alert alert-warning small", tags$ul(lapply(mr$warnings, tags$li)))),
        tagList(h6("Onset-completeness diagnostic"), kv_table(mr$completeness_trend),
                h6("Assumptions"), tags$ul(class = "small", lapply(mr$assumptions, tags$li)))),
      img_or_none(r$dir, "04_visualise/growth_fit.png", "growth fit"))
  }

  ui_visualise <- function(r) {
    figs <- read_json_safe(file.path(r$dir, "04_visualise", "figures.json"))
    stage_block(r, "visualise",
      lapply(figs, function(f) tagList(h6(f$title, span(class = "small text-body-secondary", sprintf(" · %s · %s plotted", f$source, f$total_plotted))),
                                       img_or_none(r$dir, file.path("04_visualise", f$file), f$title))))
  }

  ui_report <- function(r) { html <- report_html(r$dir); stage_block(r, "report", if (!is.null(html)) div(class = "markdown-body border rounded p-3", HTML(html))) }

  ui_log <- function(r) {
    m <- r$manifest
    ev <- do.call(rbind, lapply(r$events, function(e) data.frame(time = e$time %||% "", event = e$event %||% "",
      stage = e$stage %||% "", detail = paste(unlist(e[setdiff(names(e), c("time", "event", "stage"))]), collapse = " "))))
    tagList(h6("Provenance (manifest.json)"),
      kv_table(list(run_id = m$run_id, mode = m$mode, spec = m$spec_source, spec_md5 = m$spec_md5, raw = m$raw_source,
                    raw_md5 = m$raw_md5, raw_lines = m$raw_lines, code_digest = m$code_digest,
                    git_commit = m$git$commit, git_dirty = m$git$dirty, contracts = m$contracts_version, R = m$r_version)),
      h6("Approvals"),
      { a <- list.files(file.path(r$dir, "approvals"), full.names = TRUE)
        if (!length(a)) p(class = "small text-body-secondary", "none") else
          df_table(do.call(rbind, lapply(a, function(f) { x <- read_json_safe(f); data.frame(stage = x$stage, approver = x$approver, time = x$time, note = x$note) }))) },
      h6("Event log (log.jsonl)"), df_table(ev),
      h6("Spec used (input/spec.yaml)"), pre_box(read_text(file.path(r$dir, "input", "spec.yaml")), "400px"))
  }

  ui_run_notes <- function(r) {
    n <- Filter(function(x) identical(x$target$run_id, r$id), notes())
    tagList(actionButton("note_run2", "Leave a note for Claude", class = "btn-sm mb-2"),
            if (!length(n)) p(class = "small text-body-secondary", "No notes on this run.") else
              lapply(n, function(x) div(class = "border rounded p-2 mb-2 small",
                div(badge(if (x$status == "done") "passed" else if (x$status == "open") "paused" else "pending", x$status), " ",
                    strong(x$kind), " · ", note_target(x), " · ", x$created),
                p(class = "mt-1 mb-1", x$text), if (nzchar(x$response %||% "")) div(class = "text-success", "Claude: ", x$response))))
  }

  # ---------------- approving in the dashboard (PIN from dashboard/start.R) ----------------
  last_approver <- function() {
    f <- Sys.glob(file.path(ROOT, "outputs", "*", "approvals", "*.json"))
    if (!length(f)) return("")
    read_json_safe(f[which.max(file.mtime(f))])$approver %||% ""
  }
  # the read-back the person confirmed in the question conversation, to compare with the protocol
  agreed_readback <- function(r) {
    src <- r$manifest$spec_source %||% ""
    d <- if (nzchar(src)) read_json_safe(dialogue_path(basename(src))) else NULL
    if (is.null(d$confirmed)) return(NULL)
    snap <- tryCatch(read_yaml(file.path(r$dir, "input", "spec.yaml")), error = function(e) NULL)
    same <- !is.null(snap) && !is.null(d$confirmed$agreed) && same_question(snap, d$confirmed$agreed)
    div(class = "readback small", strong("The question you agreed in the conversation"),
        sprintf(" (%s, %s):", d$confirmed$by, substr(d$confirmed$time, 1, 16)),
        div(class = "markdown-body", HTML(md_html(d$confirmed$readback))),
        if (!same) div(class = "text-danger", strong("The spec changed after you confirmed this read-back."),
                       " The run's question or hypothesis differs from what you agreed: compare it with the protocol before approving."))
  }
  approving <- reactiveVal(NULL)   # list(dir, stage) while the dialog is open
  pin_tries <- reactiveVal(0)      # so "What's next" notices a lock after five wrong PINs
  observeEvent(input$approve_open, {
    r <- run(); req(r, identical(r$status, "paused"))
    stage <- tail(unlist(r$status_file$completed_stages), 1)
    approving(list(dir = r$dir, stage = stage))
    showModal(modalDialog(
      title = sprintf("Approve the %s", STAGE_PLAIN[[stage]]),
      p(strong(r$title)), p(class = "small text-body-secondary mb-2", basename(r$dir)),
      p(sprintf("You confirm that you reviewed %s and agree with it.", CHECKPOINT_WHAT[[stage]]),
        "The approval is bound to exactly these files: if anything changes later, it no longer counts."),
      if (stage == "protocol") p(class = "small", strong("After this the research question is locked"), " for this run."),
      if (stage == "protocol") agreed_readback(r),
      textInput("approve_by", "Your name", value = last_approver(), width = "100%"),
      textInput("approve_note", "Note (optional)", width = "100%", placeholder = "e.g. checked the PECO table against the request"),
      passwordInput("approve_pin", "Approval PIN (the one you typed in your terminal)", width = "100%"),
      uiOutput("approve_msg"),
      footer = tagList(modalButton("Cancel"), actionButton("approve_go", "Approve and continue the run", class = "btn-primary")),
      easyClose = FALSE))
  })
  approve_msg <- reactiveVal(NULL)
  output$approve_msg <- renderUI({ m <- approve_msg(); if (!is.null(m)) div(class = "alert alert-danger small py-2 mb-0", m) })
  observeEvent(input$approve_go, {
    a <- approving(); req(a)
    res <- approve_in_dashboard(a$dir, a$stage, input$approve_by, input$approve_note, input$approve_pin)
    updateTextInput(session, "approve_pin", value = ""); pin_tries(pin_tries() + 1)
    if (!isTRUE(res$ok)) { approve_msg(paste0("Not approved: ", res$message, ".")); return() }
    approve_msg(NULL); approving(NULL); removeModal()
    start_job("run", c("run_pipeline.R", "--resume", sub(paste0("^", ROOT, "/"), "", normalizePath(a$dir, winslash = "/"))), "resume")
    showNotification(sprintf("Approved the %s. The run continues.", STAGE_PLAIN[[a$stage]]), type = "message", duration = 8)
  })

  observeEvent(input$run_resume, {
    r <- run(); req(r)
    start_job("run", c("run_pipeline.R", "--resume", sub(paste0("^", ROOT, "/"), "", normalizePath(r$dir, winslash = "/"))), "resume")
    showNotification("Continuing the run…", type = "message")
  })
  observeEvent(input$run_again, {
    r <- run(); req(r)
    src <- r$manifest$spec_source %||% ""
    if (!nzchar(src) || !file.exists(rp(src))) { showNotification("The spec of this run is no longer in specs/.", type = "error"); return() }
    run_job_id(start_job("run", c("run_pipeline.R", src), basename(src)))
    showNotification("Starting the analysis again…", type = "message")
  })
  observeEvent(input$based_on, {
    r <- run(); req(r)
    src <- r$manifest$spec_source %||% ""
    sel_run(NULL); phase_view("question")
    if (nzchar(src) && basename(src) %in% spec_files()) updateSelectInput(session, "spec_file", selected = basename(src))
    showNotification("Based on this run's spec. Revise the question or hypothesis in step 1.", type = "message", duration = 6)
  })

  # ---------------- note modal ----------------
  note_modal <- function(run_id = NULL, stage = NULL, skill = NULL, kind = "issue", text = "") {
    nm_run(run_id)
    checks <- if (!is.null(run_id) && !is.null(stage)) {
      v <- validation(sel_run(), stage); vapply(v$checks %||% list(), function(k) k$id, "")
    } else character()
    showModal(modalDialog(title = "Note for Claude", size = "l", easyClose = TRUE,
      p(class = "small text-body-secondary", "Saved in ", code("feedback/notes/"), ". Tell Claude ", em("handle the dashboard notes"),
        "; it changes the spec, a stage's run.R or SKILL.md, reruns the checks and answers here."),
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

  # ---------------- a new analysis: question and data ----------------
  observe(updateSelectInput(session, "spec_file", choices = spec_files(), selected = keep_or(isolate(input$spec_file), "example_outbreak.yaml")))
  spec_status <- reactiveVal(NULL)
  observeEvent(input$spec_file, {
    req(input$spec_file); txt0 <- read_text(rp("specs", input$spec_file))
    updateTextAreaInput(session, "spec_text", value = txt0); spec_status(NULL)
    co <- tryCatch(yaml.load(txt0)$data$cutoff_date, error = function(e) NULL)
    updateTextInput(session, "cutoff_in", value = if (is_filled(co)) as.character(co) else "")
  })
  spec_text_d <- debounce(reactive(input$spec_text %||% ""), 600)
  spec_now <- reactive({ s <- tryCatch(yaml.load(spec_text_d()), error = function(e) NULL); if (is.list(s)) s else list() })
  spec_check_now <- reactive(check_spec_text(spec_text_d()))

  output$q_checklist <- renderUI({
    d <- dlg(); s <- spec_now()
    from_talk <- !is.null(d) && !is_example() && is.null(d$confirmed) && awaiting_confirmation()
    items <- question_items(if (from_talk) card_as_spec(d$card, s) else s)
    open <- if (from_talk) unlist(d$open_points) else NULL
    tagList(h6(class = "mt-2", "Your protocol, so far"),
      if (from_talk) p(class = "small text-body-secondary mb-1", "From the conversation; written into the spec when you confirm the read-back."),
      checklist(items),
      if (length(open)) div(class = "small mt-2", strong("Still to talk about: "), paste(open, collapse = "; ")),
      p(class = "small text-body-secondary mt-2 mb-0", "● still to pin down · ○ optional · The research question is locked when you approve it ",
        "after the run's first stage; it cannot change afterwards."))
  })
  output$d_checklist <- renderUI({
    s <- spec_now()
    tagList(h6("What the analysis needs from your data"), checklist(data_items(s)),
            h6(class = "mt-3", "Column mapping"), df_table(column_mapping(s)))
  })

  observeEvent(input$spec_new, showModal(modalDialog(title = "Start a new spec", easyClose = TRUE,
    textInput("new_spec_id", "Short name for this analysis (letters, digits, _ and -)", placeholder = "measles_north_2026"),
    p(class = "small text-body-secondary", "It starts with an empty question, which you then talk through with Claude, and the worked example's other choices."),
    footer = tagList(modalButton("Cancel"), actionButton("new_spec_ok", "Create", class = "btn-primary")))))
  observeEvent(input$new_spec_ok, {
    id <- gsub("[^A-Za-z0-9_-]", "_", trimws(input$new_spec_id))
    if (!nzchar(id)) { showNotification("Give it a name.", type = "warning"); return() }
    dest <- rp("specs", paste0(id, ".yaml"))
    if (file.exists(dest)) { showNotification(sprintf("specs/%s.yaml exists already; selected it.", id), type = "warning") }
    else writeLines(new_spec_text(id), dest)
    removeModal()
    updateSelectInput(session, "spec_file", choices = spec_files(), selected = basename(dest))
  })
  # ---------------- the question conversation (dashboard/interview.R) ----------------
  dlg <- reactiveVal(NULL); chat_job <- reactiveVal(NULL); chat_err <- reactiveVal(NULL)
  is_example <- reactive(identical(input$spec_file, "example_outbreak.yaml"))
  observeEvent(input$spec_file, {
    req(input$spec_file)
    s <- tryCatch(read_yaml(rp("specs", input$spec_file)), error = function(e) NULL)
    dlg(read_dialogue(input$spec_file, s)); chat_err(NULL)
  }, priority = -1)
  # a conversation is going on and its result is not confirmed (or changed since)
  awaiting_confirmation <- reactive({
    d <- dlg(); if (is.null(d) || is_example()) return(FALSE)
    talked <- any(vapply(d$turns, function(t) identical(t$role, "human"), TRUE))
    talked && is.null(d$confirmed)
  })
  output$chat_log <- renderUI({
    d <- dlg(); req(d)
    if (is_example()) return(div(class = "chat small text-body-secondary",
      "This is the worked example; its question is fixed. Press ", strong("Start a new spec"), " to talk through your own question."))
    msgs <- lapply(d$turns, function(t) div(class = paste0("msg msg-", t$role), t$text))
    div(class = "chat", id = "chat_box", msgs,
        if (!is.null(chat_job())) div(class = "msg msg-claude text-body-secondary", em("Claude is thinking…")),
        tags$script("var c=document.getElementById('chat_box'); if(c) c.scrollTop=c.scrollHeight;"))
  })
  output$chat_readback <- renderUI({
    d <- dlg(); req(d, !is_example())
    if (!is.null(d$confirmed)) return(div(class = "alert alert-success small py-2",
      sprintf("You confirmed this question on %s (%s). It is in your spec. Keep talking to change it; you then confirm again.",
              substr(d$confirmed$time, 1, 16), d$confirmed$by)))
    if (!identical(d$stage, "readback") || !nzchar(d$readback %||% "")) return(NULL)
    div(class = "readback", h6("Claude's read-back of your question"), div(class = "markdown-body small", HTML(md_html(d$readback))),
      div(class = "d-flex gap-2 align-items-end flex-wrap mt-2",
        textInput("chat_by", "Your name", value = keep_or(isolate(input$chat_by), last_approver()), width = "200px"),
        actionButton("chat_yes", "Yes, this is my question", class = "btn-sm btn-success mb-3"),
        span(class = "small text-body-secondary mb-3", "Not quite? Say what to change below.")))
  })
  output$chat_status <- renderUI({
    e <- chat_err(); if (is.null(e)) return(NULL)
    if (isTRUE(e$signed_out)) {
      eng <- interview_engine()
      return(div(class = "small text-danger", "Claude is not signed in for the dashboard yet. Once, in PowerShell: ",
                 copy_box(sprintf('& "%s" auth login', gsub("/", "\\\\", eng$cmd %||% "claude"))), "then press Send again."))
    }
    span(class = "small text-danger", e$message %||% e)
  })
  observeEvent(input$chat_send, {
    m <- trimws(input$chat_msg %||% ""); d <- dlg()
    if (!is.null(chat_job())) { showNotification("Claude is still answering; send this when the reply is there.", type = "warning"); return() }
    req(nzchar(m), d)
    if (is_example()) { showNotification("Start a new spec first: the worked example is the template.", type = "warning"); return() }
    d <- add_turn(d, "human", m); d$confirmed <- NULL
    write_dialogue(d); dlg(d); updateTextAreaInput(session, "chat_msg", value = ""); chat_err(NULL)
    chat_job(tryCatch(start_interview_turn(d), error = function(e) { chat_err(list(message = conditionMessage(e))); NULL }))
  })
  observe(updateActionButton(session, "chat_send", label = if (is.null(chat_job())) "Send" else "Claude is answering…",
                             disabled = !is.null(chat_job())))
  observe({
    job <- chat_job(); req(job)
    if (job$process$is_alive()) {
      if (difftime(Sys.time(), job$started, units = "secs") < 240) { invalidateLater(700); return() }
      job$process$kill(); chat_job(NULL); chat_err(list(message = "Claude took too long to answer; press Send again.")); return()
    }
    r <- finish_interview_turn(job); chat_job(NULL)
    if (!isTRUE(r$ok)) { chat_err(r); return() }
    res <- r$result; d <- isolate(dlg())
    d <- add_turn(d, "claude", res$reply)
    d$card <- merge_card(empty_card(), res$card %||% list()); d$stage <- res$stage %||% "interviewing"
    d$readback <- res$readback %||% ""; d$open_points <- res$open_points %||% list()
    write_dialogue(d); dlg(d)
  })
  observeEvent(input$chat_yes, {
    d <- dlg(); req(d, identical(d$stage, "readback"), !is_example())
    by <- trimws(input$chat_by %||% "")
    if (!nzchar(by)) { showNotification("Give your name.", type = "warning"); return() }
    new <- apply_card_to_spec(input$spec_text, d$card)
    writeLines(new, rp("specs", input$spec_file), useBytes = TRUE)
    updateTextAreaInput(session, "spec_text", value = new)
    d$confirmed <- list(by = by, time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), readback = d$readback, agreed = agreed_part(yaml.load(new)),
                        spec_md5 = unname(tools::md5sum(rp("specs", input$spec_file))))
    d <- add_turn(d, "system", sprintf("%s confirmed the read-back; the question is written into specs/%s.", by, input$spec_file))
    write_dialogue(d); dlg(d)
    showNotification("Your question is in the spec. Next: your data.", type = "message")
  })

  observe(updateSelectInput(session, "data_file", choices = data_files(), selected = keep_or(isolate(input$data_file), data_files()[1])))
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
  observeEvent(input$use_data, {
    req(input$data_file)
    new <- set_spec_data(input$spec_text, input$data_file)
    co <- trimws(input$cutoff_in %||% "")
    if (nzchar(co)) {
      if (is.na(as.Date(co, optional = TRUE))) { showNotification("The cutoff date must be YYYY-MM-DD.", type = "warning"); return() }
      new <- sub('(?m)^(  cutoff_date:\\s*)[^#\n]*', paste0('\\1"', co, '"         '), new, perl = TRUE)
    }
    updateTextAreaInput(session, "spec_text", value = new)
    showNotification("The spec now points at this file, with the columns matched where the names were recognised. Save it before running.", type = "message", duration = 6)
  })

  observeEvent(input$spec_check, spec_status(check_spec_text(input$spec_text)))
  save_spec <- function() {
    if (input$spec_file == "example_outbreak.yaml" && !identical(trimws(read_text(rp("specs", input$spec_file))), trimws(input$spec_text))) {
      showNotification("The worked example is the template and is not changed. Start a new spec to make your own.", type = "warning"); return(FALSE) }
    writeLines(input$spec_text, rp("specs", input$spec_file)); TRUE
  }
  observeEvent(input$spec_save, { req(input$spec_file); if (save_spec()) { spec_status(check_spec_text(input$spec_text)); showNotification(paste0("Saved specs/", input$spec_file), type = "message") } })
  output$spec_result <- renderUI({
    s <- spec_status(); if (is.null(s)) return(NULL)
    if (s$ok) div(class = "alert alert-success small py-2 mt-2", "The spec passes the preflight check and its columns exist in the data.")
    else div(class = "alert alert-danger small py-2 mt-2", strong("Problems:"), tags$ul(lapply(s$errors, tags$li)))
  })
  observeEvent(input$run_start, {
    req(input$spec_file)
    if (!save_spec()) return()
    s <- check_spec_text(input$spec_text); spec_status(s)
    if (!s$ok) return()
    run_job_id(start_job("run", c("run_pipeline.R", file.path("specs", input$spec_file)), input$spec_file))
  })
  # when the started run has a folder, open it
  observe({
    tick(); id <- run_job_id(); if (is.null(id)) return()
    j <- job_info(id); dir <- trimws(sub("^Run folder:\\s*", "", grep("^Run folder:", j$output, value = TRUE)))
    if (length(dir)) { run_job_id(NULL); sel_run(normalizePath(rp(tail(dir, 1)), winslash = "/")) }
    else if (!j$alive) { run_job_id(NULL); showModal(modalDialog(title = "The run did not start", pre_box(paste(j$output, collapse = "\n"), "400px"), easyClose = TRUE)) }
  })
  output$run_job <- renderUI({
    tick(); id <- run_job_id(); if (is.null(id)) return(NULL); j <- job_info(id)
    div(class = "next-box next-busy", sprintf("Starting the run… (%ds)", j$secs))
  })

  # ---------------- workshop: evaluate ----------------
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

  # ---------------- workshop: skills ----------------
  skill_dir <- reactive(rp("skills", input$skill))
  code_html <- function(f) if (file.exists(f)) pre_box(read_text(f), "70vh") else p(class = "text-body-secondary", "(no file)")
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

  # ---------------- knowledge (Learn step and Workshop) ----------------
  ledger <- reactivePoll(3000, session, function() mtime(rp("knowledge", "ledger.jsonl")), ledger_entries)
  ui_ledger <- function() {
    l <- ledger()
    if (!length(l)) return(p(class = "text-body-secondary", "Empty: no completed analysis has stated a hypothesis yet. ",
                             "Every completed analysis with a hypothesis adds one line, written by the pipeline only."))
    g <- function(x, ...) { v <- x; for (k in c(...)) v <- v[[k]] %||% NULL; if (is.null(v)) "" else paste(format(unlist(v)), collapse = ", ") }
    df_table(do.call(rbind, lapply(l, function(x) data.frame(
      seq = g(x, "seq"), recorded = substr(g(x, "recorded"), 1, 16), run = g(x, "run_id"),
      hypothesis = paste0(g(x, "hypothesis", "id"), "@", g(x, "hypothesis", "version")),
      statement = g(x, "hypothesis", "statement"), r = g(x, "estimate", "estimate"),
      lower = g(x, "estimate", "lower"), upper = g(x, "estimate", "upper"), drift = g(x, "drift"),
      outcome = g(x, "outcome")))))
  }
  ui_theory <- function() {
    t <- read_text(rp("knowledge", "THEORY.md"))
    tagList(if (nzchar(t)) div(class = "markdown-body", HTML(md_html(t))) else p(class = "text-body-secondary", "Not written yet."),
            p(class = "small text-body-secondary mt-2", "Updating this summary writes to the protected knowledge/ folder; run it yourself:"),
            copy_box(human_cmd("framework/learn.R status")))
  }
  output$ledger_ws <- renderUI(ui_ledger())
  output$theory_ws <- renderUI({ tick(); ui_theory() })

  # ---------------- workshop: notes ----------------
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
        tags$li("Leave notes on analyses, stages, checks or skills (the note buttons on each page)."),
        tags$li("Tell Claude: ", em("handle the dashboard notes"), "."),
        tags$li("Claude fixes the spec, a stage's run.R or SKILL.md on a branch, reruns lint, probes and the evaluation, and answers each note here."),
        tags$li("Check the result, then mark the note done or reopen it."))))
    n <- read_json_safe(file.path(NOTE_DIR, paste0(id, ".json")))
    tagList(div(badge(if (n$status == "done") "passed" else "paused", n$status), " ", strong(n$kind), " · ", n$created),
      p(class = "small text-body-secondary", note_target(n)),
      div(class = "border rounded p-2 mb-2", style = "white-space:pre-wrap", n$text),
      if (nzchar(n$response %||% "")) div(class = "border border-success rounded p-2 mb-2", strong("Claude: "), div(style = "white-space:pre-wrap", n$response),
        if (length(n$changed_files)) div(class = "small mt-1", "Changed: ", lapply(unlist(n$changed_files), function(f) tagList(code(f), " ")))),
      if (!is.null(n$target$run_id)) actionButton("note_open_run", "Open the analysis", class = "btn-sm"),
      div(class = "d-flex gap-2 mt-2", lapply(setdiff(NOTE_STATUSES, n$status), function(s)
        actionButton(paste0("ns_", s), paste("Mark", gsub("_", " ", s)), class = "btn-sm btn-outline-secondary"))))
  })
  for (s in NOTE_STATUSES) local({ st <- s; observeEvent(input[[paste0("ns_", st)]], { req(sel_note()); set_note_status(sel_note(), st) }) })
  observeEvent(input$note_open_run, {
    n <- read_json_safe(file.path(NOTE_DIR, paste0(sel_note(), ".json")))
    d <- run_dirs(TRUE); d <- d[basename(d) == n$target$run_id]
    if (length(d)) { sel_run(d[1]); nav_select("nav", "Analysis") }
  })
}

shinyApp(ui, server)
