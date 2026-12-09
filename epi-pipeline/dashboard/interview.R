# The question conversation (step 1): Claude interviews the person about their research question,
# one question at a time, and keeps a protocol card up to date. Claude gets no tools and no data:
# only its instructions (skills/epi-protocol/interview.md), the card so far and the conversation.
# The read-back, once the person confirms it, is written into the spec's question: and hypothesis:
# blocks. The conversation is kept in specs/dialogues/<spec id>.json.
#
# Engine: the Claude Code program, headless (claude -p). Found as $EPI_CLAUDE, `claude` on PATH, or
# the copy the Claude desktop app installs. It needs to be signed in once (claude auth login).
# EPI_INTERVIEW_ENGINE=mock uses dashboard/interview_mock.R instead (for testing the dashboard).

INTERVIEW_INSTRUCTIONS <- rp("skills", "epi-protocol", "interview.md")
INTERVIEW_MODEL <- Sys.getenv("EPI_INTERVIEW_MODEL", "sonnet")
INTERVIEW_SCHEMA <- paste0(
  '{"type":"object","additionalProperties":false,"required":["reply","stage","readback","open_points","card"],"properties":{',
  '"reply":{"type":"string"},"stage":{"type":"string","enum":["interviewing","readback"]},"readback":{"type":"string"},',
  '"open_points":{"type":"array","items":{"type":"string"}},',
  '"card":{"type":"object","additionalProperties":false,"required":["title","disease","purpose","question_text","population_description",',
  '"districts","sex","age_range","exposure_description","comparator_description","outcome_description",',
  '"date_basis","missing_onset","recent_days","confidence_level",',
  '"cutoff_date","fit_window_start","fit_window_end","hypothesis"],"properties":{',
  '"title":{"type":"string"},"disease":{"type":"string"},"purpose":{"type":"string"},"question_text":{"type":"string"},',
  '"population_description":{"type":"string"},',
  '"districts":{"type":"array","items":{"type":"string"},"description":"[\\"all\\"], a list of district names, or [] if not agreed"},',
  '"sex":{"type":"array","items":{"type":"string"},"description":"[\\"all\\"], a list of m, f, unknown, or [] if not agreed"},',
  '"age_range":{"type":"string","description":"all, min-max in years, or empty if not agreed"},',
  '"exposure_description":{"type":"string"},"comparator_description":{"type":"string"},"outcome_description":{"type":"string"},',
  '"date_basis":{"type":"string","enum":["onset","report"],"description":"count cases by onset date (default) or by report date"},',
  '"missing_onset":{"type":"string","enum":["exclude","impute"],"description":"cases without onset date: left out (default) or onset imputed from the report date"},',
  '"recent_days":{"type":"string","enum":["trim","nowcast"],"description":"most recent days: left out (default) or corrected for reporting delay"},',
  '"confidence_level":{"type":"number"},"cutoff_date":{"type":"string","description":"YYYY-MM-DD or empty"},',
  '"fit_window_start":{"type":"string","description":"YYYY-MM-DD, or empty for auto"},"fit_window_end":{"type":"string"},',
  '"hypothesis":{"type":"object","additionalProperties":false,"required":["asked","present","id","version","statement","rationale","region_kind","region_values"],"properties":{',
  '"asked":{"type":"boolean","description":"the person has answered whether they have one"},"present":{"type":"boolean"},',
  '"id":{"type":"string"},"version":{"type":"integer"},"statement":{"type":"string"},"rationale":{"type":"string"},',
  '"region_kind":{"type":"string","enum":["","at_least","at_most","between","outside"]},',
  '"region_values":{"type":"array","items":{"type":"number"}}}}}}}}')

OPENING <- paste("Hello! Before anything runs, let's pin down your question together, so that we both understand it the same way.",
                 "I won't look at the data. In your own words: what do you want to find out, and what decision will it help with?")
FIXED <- list(exposure = "Symptom onset on day t+1 within the fit window.",
              comparator = "Symptom onset on day t (one day earlier) within the fit window.",
              outcome = "Number of population cases with a known, plausible symptom onset date per onset day.")

empty_card <- function() list(title = "", disease = "", purpose = "", question_text = "", population_description = "",
  districts = list(), sex = list(), age_range = "", exposure_description = FIXED$exposure, comparator_description = FIXED$comparator,
  outcome_description = FIXED$outcome, date_basis = "onset", missing_onset = "exclude", recent_days = "trim", confidence_level = 0.95, cutoff_date = "", fit_window_start = "", fit_window_end = "",
  hypothesis = list(asked = FALSE, present = FALSE, id = "H1", version = 1L, statement = "", rationale = "", region_kind = "", region_values = list()))

# fill a card field by field (modifyList would drop unnamed lists such as districts or region values)
merge_card <- function(base, new) {
  for (k in names(base)) if (!is.null(new[[k]])) base[[k]] <- if (k == "hypothesis") merge_card(base[[k]], new[[k]]) else new[[k]]
  base
}
filled <- function(x) is_filled(x) && !identical(trimws(as.character(x)[1]), "")
# the card that a spec already holds (so a conversation about an existing spec starts from it)
card_from_spec <- function(s) {
  c0 <- empty_card(); q <- s$question %||% list(); pop <- q$population %||% list(); h <- s$hypothesis
  pick <- function(x) if (filled(x)) as.character(x) else ""
  lst <- function(x) if (is.null(x)) list() else as.list(unlist(x))
  fw <- s$model$fit_window
  c0$title <- pick(s$analysis$question); c0$disease <- pick(s$analysis$disease); c0$question_text <- pick(q$text)
  c0$population_description <- pick(pop$description)
  c0$districts <- if (filled(pop$description)) lst(pop$districts) else list()
  c0$sex <- if (filled(pop$description)) lst(pop$sex) else list()
  c0$age_range <- if (!filled(pop$description) || is.null(pop$age_years)) "" else if (identical(pop$age_years, "all")) "all" else paste(unlist(pop$age_years), collapse = "-")
  c0$confidence_level <- q$confidence_level %||% 0.95
  for (k in c("date_basis", "missing_onset", "recent_days")) if (filled(q$outcome[[k]])) c0[[k]] <- q$outcome[[k]]
  c0$cutoff_date <- pick(s$data$cutoff_date)
  if (length(fw) == 2) { c0$fit_window_start <- as.character(fw[[1]]); c0$fit_window_end <- as.character(fw[[2]]) }
  if (!is.null(h)) c0$hypothesis <- list(asked = TRUE, present = TRUE, id = h$id %||% "H1", version = as.integer(h$version %||% 1L),
    statement = pick(h$statement), rationale = pick(h$rationale), region_kind = names(h$region)[1] %||% "", region_values = lst(h$region[[1]]))
  c0
}

# the card as spec fields (for the checklist, and for writing the spec)
card_question <- function(card) {
  all_or <- function(x) { x <- unlist(x); if (!length(x) || identical(x, "all")) "all" else as.list(x) }
  age <- card$age_range %||% ""
  age_val <- if (!nzchar(age) || identical(age, "all")) "all" else as.list(as.numeric(strsplit(age, "-", fixed = TRUE)[[1]]))
  list(type = "growth_trend", text = card$question_text %||% "",
       population = list(description = card$population_description %||% "", districts = all_or(card$districts),
                         sex = all_or(card$sex), age_years = age_val),
       exposure = list(description = card$exposure_description %||% FIXED$exposure),
       comparator = list(description = card$comparator_description %||% FIXED$comparator),
       outcome = c(list(description = card$outcome_description %||% FIXED$outcome),
                   # v0.9: written only when they differ from the defaults, so existing specs stay as they were
                   if (!identical(card$date_basis %||% "onset", "onset")) list(date_basis = card$date_basis),
                   if (!identical(card$missing_onset %||% "exclude", "exclude")) list(missing_onset = card$missing_onset),
                   if (!identical(card$recent_days %||% "trim", "trim")) list(recent_days = card$recent_days)),
       effect_measure = "log_incidence_rate_ratio_per_day", confidence_level = card$confidence_level %||% 0.95)
}
card_hypothesis <- function(card) {
  h <- card$hypothesis
  if (!isTRUE(h$present)) return(NULL)
  v <- unlist(h$region_values)
  list(id = h$id %||% "H1", version = as.integer(h$version %||% 1L), statement = h$statement %||% "", rationale = h$rationale %||% "",
       parameter = "growth_rate",
       region = setNames(list(if (h$region_kind %in% c("between", "outside")) as.list(v) else v[1]), h$region_kind %||% "at_least"))
}
card_fit_window <- function(card) if (filled(card$fit_window_start) && filled(card$fit_window_end)) list(card$fit_window_start, card$fit_window_end) else "auto"
card_as_spec <- function(card, s) {
  s$analysis$question <- card$title; s$question <- card_question(card)
  s$data$cutoff_date <- card$cutoff_date; s$model$fit_window <- card_fit_window(card)
  s$hypothesis <- card_hypothesis(card)
  s
}

# Write the card into the spec text: the question: and hypothesis: blocks are replaced; the title,
# disease, cutoff date and fit window lines are changed in place; every other line and comment stays.
yq <- function(x) as.character(jsonlite::toJSON(as.character(x %||% ""), auto_unbox = TRUE))   # a JSON string is a valid YAML scalar
apply_card_to_spec <- function(text, card) {
  L <- strsplit(text, "\n", fixed = TRUE)[[1]]
  block <- function(L, key) {           # first and last line of a top-level block (without trailing blanks)
    i <- grep(paste0("^", key, ":"), L)[1]; if (is.na(i)) return(NULL)
    j <- i + 1; while (j <= length(L) && !grepl("^[A-Za-z_#]", L[j])) j <- j + 1
    j <- j - 1; while (j > i && !nzchar(trimws(L[j]))) j <- j - 1
    c(i, j)
  }
  replace_block <- function(L, key, new) {
    b <- block(L, key)
    if (is.null(b)) return(if (length(new)) c(L, "", new) else L)
    c(L[seq_len(b[1] - 1)], new, L[-seq_len(b[2])])
  }
  set_line <- function(L, pattern, line) { i <- grep(pattern, L)[1]; if (!is.na(i)) L[i] <- line; L }
  as_lines <- function(x) strsplit(sub("\n$", "", as.yaml(x, indent.mapping.sequence = TRUE)), "\n", fixed = TRUE)[[1]]
  L <- replace_block(L, "question", c("# The formal research question (PECO), agreed in the question conversation (step 1 of the dashboard).",
                                     as_lines(list(question = card_question(card)))))
  L <- set_line(L, "^  question:", paste0("  question: ", yq(card$title)))
  if (filled(card$disease)) L <- set_line(L, "^  disease:", paste0("  disease: ", yq(card$disease)))
  if (filled(card$cutoff_date)) L <- set_line(L, "^  cutoff_date:", paste0("  cutoff_date: ", yq(card$cutoff_date)))
  fw <- card_fit_window(card)
  L <- set_line(L, "^  fit_window:", paste0("  fit_window: ", if (identical(fw, "auto")) "auto" else sprintf("[%s, %s]", yq(fw[[1]]), yq(fw[[2]]))))
  h <- card_hypothesis(card)
  L <- replace_block(L, "hypothesis", if (is.null(h)) character() else
    c("# Stated before the data were seen, in the question conversation.", as_lines(list(hypothesis = h))))
  paste(c(L, if (!nzchar(L[length(L)])) NULL else ""), collapse = "\n")
}

# what the read-back fixed, to compare with a run's own copy of the spec at the protocol approval
agreed_part <- function(s) list(title = s$analysis$question, question = s$question, hypothesis = s$hypothesis,
                                cutoff_date = s$data$cutoff_date, fit_window = s$model$fit_window)
same_question <- function(snap, agreed) {
  norm <- function(x) as.character(toJSON(yaml.load(as.yaml(x)), auto_unbox = TRUE, digits = NA, null = "null"))
  identical(norm(agreed_part(snap)), norm(agreed))
}

# ---- the conversation file ----------------------------------------------------------------------
dialogue_path <- function(spec_file) rp("specs", "dialogues", sub("\\.ya?ml$", ".json", spec_file))
read_dialogue <- function(spec_file, spec = NULL) {
  d <- read_json_safe(dialogue_path(spec_file))
  if (!is.null(d)) { d$card <- merge_card(empty_card(), d$card %||% list()); return(d) }
  card <- if (!is.null(spec) && filled(spec$question$text)) card_from_spec(spec) else empty_card()
  list(spec = spec_file, turns = list(list(role = "claude", text = OPENING, time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"))),
       card = card, stage = "interviewing", readback = "", open_points = list(), confirmed = NULL)
}
write_dialogue <- function(d) {
  dir.create(dirname(dialogue_path(d$spec)), showWarnings = FALSE, recursive = TRUE)
  write_json(d, dialogue_path(d$spec), auto_unbox = TRUE, pretty = TRUE, null = "null")
}
add_turn <- function(d, role, text) { d$turns <- c(d$turns, list(list(role = role, text = text, time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S")))); d }

# ---- the engine ---------------------------------------------------------------------------------
interview_engine <- function() {
  if (identical(Sys.getenv("EPI_INTERVIEW_ENGINE"), "mock")) return(list(kind = "mock", cmd = RSCRIPT, label = "test stand-in"))
  exe <- Sys.getenv("EPI_CLAUDE")
  if (!nzchar(exe)) exe <- unname(Sys.which("claude"))
  if (!nzchar(exe) && .Platform$OS.type == "windows") {
    c <- Sys.glob(file.path(Sys.getenv("LOCALAPPDATA"), "Claude-Data", "*", "claude-code", "*", "*", "claude.exe"))
    if (length(c)) exe <- c[which.max(file.mtime(c))]
  }
  if (!nzchar(exe)) NULL else list(kind = "claude", cmd = normalizePath(exe, winslash = "/"), label = "Claude")
}

start_interview_turn <- function(d) {
  eng <- interview_engine(); if (is.null(eng)) stop("Claude Code was not found on this computer")
  input <- tempfile("interview-", fileext = ".json")
  conv <- lapply(d$turns, function(t) list(from = if (t$role == "human") "person" else t$role, text = t$text))
  writeLines(as.character(toJSON(list(card_so_far = d$card, stage_so_far = d$stage, conversation = conv),
                                 auto_unbox = TRUE, pretty = TRUE, null = "null")), input, useBytes = TRUE)
  out <- tempfile("interview-", fileext = ".out")
  wd <- file.path(tempdir(), "interview"); dir.create(wd, showWarnings = FALSE)   # an empty folder: no project files to see
  args <- if (eng$kind == "mock") c(rp("dashboard", "interview_mock.R")) else
    c("-p", "Continue the protocol interview. The JSON on standard input holds the card so far and the whole conversation; answer the person's last message.",
      "--system-prompt-file", INTERVIEW_INSTRUCTIONS, "--tools", "", "--strict-mcp-config", "--no-session-persistence",
      "--setting-sources", "", "--output-format", "json", "--json-schema", INTERVIEW_SCHEMA, "--model", INTERVIEW_MODEL)
  p <- processx::process$new(eng$cmd, args, stdin = input, stdout = out, stderr = "2>&1", wd = wd, cleanup = TRUE)
  list(process = p, out = out, started = Sys.time())
}

# list(ok, result (the structured answer), message, signed_out)
finish_interview_turn <- function(job) {
  txt <- paste(readLines(job$out, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  env <- tryCatch(fromJSON(txt, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(env)) return(list(ok = FALSE, message = paste("Claude did not answer in the expected form:", substr(txt, 1, 300))))
  if (isTRUE(env$is_error)) return(list(ok = FALSE, signed_out = identical(env$api_error, "no_credential") || grepl("login", env$result %||% "", ignore.case = TRUE),
                                         message = env$result %||% "Claude reported an error"))
  res <- env$structured_output
  if (is.null(res) && is.character(env$result))
    res <- tryCatch(fromJSON(gsub("^\\s*```(json)?|```\\s*$", "", env$result), simplifyVector = FALSE), error = function(e) NULL)
  if (!is.list(res) || is.null(res$reply)) return(list(ok = FALSE, message = "Claude's answer had no reply"))
  list(ok = TRUE, result = res)
}
