# Shared harness functions: contracts, spec preflight, hashing, manifest,
# structural output checks and validation-result checks.
# Sourced by run_pipeline.R, framework/approve.R and evals/score.R.

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })

# ---- platform (Windows) -------------------------------------------------------
# Child processes use the same R ("Rscript ..."), also when R is not on PATH. On Windows,
# winget's command aliases (z3) and Git's Unix tools (sha256sum) are added at the end of PATH.
IS_WINDOWS <- .Platform$OS.type == "windows"
local({
  la <- Sys.getenv("LOCALAPPDATA")
  tail_dirs <- if (IS_WINDOWS) c(file.path(la, "Microsoft", "WinGet", "Links"),
                                 Sys.glob(file.path(la, "Microsoft", "WinGet", "Packages", "Microsoft.Z3_*", "*", "bin")),
                                 file.path(Sys.getenv("ProgramFiles"), "Git", "usr", "bin")) else character()
  tail_dirs <- tail_dirs[nzchar(tail_dirs) & dir.exists(tail_dirs)]
  Sys.setenv(PATH = paste(c(R.home("bin"), Sys.getenv("PATH"), tail_dirs), collapse = .Platform$path.sep))
})
# system2 with environment variables "NAME=value": system2's own env= does not work on
# Windows, so they are set in this process for the call and restored afterwards.
system2_env <- function(command, args = character(), ..., env = character()) {
  if (!length(env)) return(system2(command, args, ...))
  nm <- sub("=.*$", "", env); val <- sub("^[^=]*=", "", env)
  old <- Sys.getenv(nm, unset = NA, names = TRUE)
  do.call(Sys.setenv, as.list(setNames(val, nm)))
  on.exit(for (n in nm) if (is.na(old[[n]])) Sys.unsetenv(n) else do.call(Sys.setenv, setNames(list(old[[n]]), n)))
  system2(command, args, ...)
}

# ---- human terminal (approvals, baseline promotion) -------------------------
# Unix: the controlling terminal /dev/tty (agent shells normally have none). Windows: the
# console (CONIN$/CONOUT$), only when standard input is a console and not redirected; agent
# shells run commands with redirected input and are refused. A practical barrier, not authentication.
stdin_is_console <- function() {
  out <- tryCatch(suppressWarnings(system2("powershell", c("-NoProfile", "-NonInteractive", "-Command",
                                                           "[Console]::IsInputRedirected"), stdout = TRUE, stderr = FALSE)),
                  error = function(e) character())
  identical(trimws(out[1]), "False")
}
human_terminal <- function() {
  # raw = TRUE: without it file() reads ahead to sniff for compression, which blocks on a console
  open1 <- function(p, mode) tryCatch(file(p, open = mode, raw = TRUE), error = function(e) NULL, warning = function(w) NULL)
  if (!IS_WINDOWS) { con <- open1("/dev/tty", "r+"); return(if (is.null(con)) NULL else list(input = con, output = con)) }
  if (!stdin_is_console()) return(NULL)
  i <- open1("CONIN$", "r"); o <- open1("CONOUT$", "w")
  if (is.null(i) || is.null(o)) return(NULL)
  list(input = i, output = o)
}
# empty lines (an Enter pressed while the command started) are skipped, up to five
ask_human <- function(term, prompt) {
  cat(prompt, file = term$output); flush(term$output)
  answer <- ""
  for (i in 1:5) { answer <- trimws(readLines(term$input, n = 1)); if (length(answer) != 1 || nzchar(answer)) break }
  close(term$input); if (!identical(term$input, term$output)) close(term$output)
  if (length(answer) != 1) "" else answer
}

md5 <-function(p) unname(tools::md5sum(p))
same_json <- function(a, b) identical(as.character(toJSON(a, auto_unbox = TRUE)), as.character(toJSON(b, auto_unbox = TRUE)))
load_contracts <- function(path = "contracts.yaml") read_yaml(path)
stage_names <- function(contracts) vapply(contracts$stages, `[[`, "", "name")
stage_of <- function(contracts, name) contracts$stages[[match(name, stage_names(contracts))]]

# ---- spec preflight ---------------------------------------------------------
get_path <- function(x, path) {
  for (k in strsplit(path, ".", fixed = TRUE)[[1]]) {
    if (!is.list(x) || is.null(x[[k]])) return(NULL)
    x <- x[[k]]
  }
  x
}

is_date <- function(v) is.character(v) && length(v) == 1 &&
  !is.na(suppressWarnings(as.Date(v, format = "%Y-%m-%d"))) &&
  format(as.Date(v, format = "%Y-%m-%d")) == v

check_spec <- function(spec, contracts) {
  errs <- character()
  add <- function(...) errs <<- c(errs, sprintf(...))
  for (path in names(contracts$spec_schema)) {
    rule <- contracts$spec_schema[[path]]
    v <- get_path(spec, path)
    if (is.null(v)) { add("%s: missing", path); next }
    ok <- switch(rule[["type"]],
      string  = is.character(v) && length(v) == 1 && nzchar(v),
      date    = is_date(v),
      integer = is.numeric(v) && length(v) == 1 && v == round(v),
      number  = is.numeric(v) && length(v) == 1 && is.finite(v),
      list    = length(v) >= (rule[["min_length"]] %||% 0),
      map     = is.list(v) && all(rule[["required_keys"]] %in% names(v)),
      enum    = length(v) == 1 && v %in% unlist(rule[["values"]]),
      all_or_list  = identical(v, "all") || (length(v) >= 1 && is.atomic(unlist(v)) && is.character(unlist(v))),
      all_or_range = identical(v, "all") || (is.numeric(unlist(v)) && length(unlist(v)) == 2 && all(is.finite(unlist(v)))),
      FALSE)
    if (!isTRUE(ok)) { add("%s: invalid value %s (expected %s%s)", path,
                           paste(format(unlist(v)), collapse = ","), rule[["type"]],
                           if (!is.null(rule[["values"]])) paste0(" in {", paste(unlist(rule[["values"]]), collapse = ", "), "}") else "")
                       next }
    if (!is.null(rule[["pattern"]]) && !grepl(rule[["pattern"]], v)) add("%s: does not match %s", path, rule[["pattern"]])
    scalar_num <- rule[["type"]] %in% c("integer", "number")
    if (scalar_num && !is.null(rule[["min"]]) && v < rule[["min"]]) add("%s: %s < %s", path, v, rule[["min"]])
    if (scalar_num && !is.null(rule[["max"]]) && v > rule[["max"]]) add("%s: %s > %s", path, v, rule[["max"]])
    if (scalar_num && !is.null(rule[["min_exclusive"]]) && v <= rule[["min_exclusive"]]) add("%s: must be > %s", path, rule[["min_exclusive"]])
    if (isTRUE(rule[["increasing"]]) && any(diff(unlist(v)) <= 0)) add("%s: must be strictly increasing", path)
    if (isTRUE(rule[["values_from_stages"]]) && !all(unlist(v) %in% stage_names(contracts)))
      add("%s: unknown stage(s) %s", path, paste(setdiff(unlist(v), stage_names(contracts)), collapse = ","))
    if (rule[["type"]] == "all_or_list" && !identical(v, "all")) {
      allowed <- c(if (!is.null(rule[["values_from"]])) unlist(get_path(spec, rule[["values_from"]])),
                   if (!is.null(rule[["values_from_keys"]])) names(get_path(spec, rule[["values_from_keys"]])),
                   unlist(rule[["extra_values"]]))
      bad <- setdiff(unlist(v), allowed)
      if (length(bad)) add("%s: unknown value(s) %s", path, paste(bad, collapse = ","))
    }
    if (rule[["type"]] == "all_or_range" && !identical(v, "all")) {
      r <- unlist(v); hi <- if (!is.null(rule[["max_from"]])) get_path(spec, rule[["max_from"]]) else Inf
      if (r[1] > r[2]) add("%s: range must be [min, max] with min <= max", path)
      if (!is.null(rule[["min"]]) && r[1] < rule[["min"]]) add("%s: lower bound below %s", path, rule[["min"]])
      if (is.numeric(hi) && r[2] > hi) add("%s: upper bound above %s", path, hi)
    }
    if (!is.null(rule[["item_required_keys"]]))
      for (i in seq_along(v)) if (!is.list(v[[i]]) || !all(rule[["item_required_keys"]] %in% names(v[[i]])))
        add("%s[%d]: needs keys %s", path, i, paste(rule[["item_required_keys"]], collapse = ", "))
  }
  # cross-field rules
  lo <- get_path(spec, "reference.plausible_onset_min"); hi <- get_path(spec, "data.cutoff_date")
  if (is_date(lo %||% "") && is_date(hi %||% "") && as.Date(lo) >= as.Date(hi))
    add("reference.plausible_onset_min must be before data.cutoff_date")
  fw <- get_path(spec, "model.fit_window")
  if (is.null(fw)) add("model.fit_window: missing (use 'auto' or two dates)")
  else if (!identical(fw, "auto")) {
    fw <- unlist(fw)
    if (length(fw) != 2 || !all(vapply(fw, is_date, TRUE))) add("model.fit_window: must be 'auto' or two YYYY-MM-DD dates")
    else if (as.Date(fw[1]) >= as.Date(fw[2])) add("model.fit_window: start must be before end")
    else if (is_date(hi %||% "") && as.Date(fw[2]) > as.Date(hi) - (spec$model$right_truncation_days %||% 0))
      add("model.fit_window: end falls inside the truncated period")
  }
  for (code in names(spec$reference$sex_codes %||% list()))
    if (!is.null(spec$reference$sex_codes[[code]]) && !is.atomic(unlist(spec$reference$sex_codes[[code]])))
      add("reference.sex_codes.%s: must be a list of codes", code)
  c(errs, check_outcome_handling(spec), check_hypothesis(spec$hypothesis))
}

# ---- outcome handling (optional; v0.9) ----------------------------------------------
# question.outcome.date_basis     onset (default) | report: count cases by onset date or by report date
# question.outcome.missing_onset  exclude (default) | impute: cases without onset date left out, or their
#                                 onset imputed from the report date (onset basis only)
# question.outcome.recent_days    trim (default) | nowcast: the last right_truncation_days left out, or the
#                                 recent onset days corrected for reporting delay (onset basis only)
# model.adjustment                imputations, max_delay_days, donor_window_days, min_donors, seed, delay_drift_days
OUTCOME_HANDLING <- list(date_basis = c("onset", "report"), missing_onset = c("exclude", "impute"),
                         recent_days = c("trim", "nowcast"))
ADJUSTMENT_RULES <- list(imputations = c(2, 200), max_delay_days = c(1, 120), donor_window_days = c(1, 60),
                         min_donors = c(1, 1000), seed = c(0, .Machine$integer.max), delay_drift_days = c(0.5, 60))
outcome_handling_of <- function(spec) {
  o <- spec$question$outcome
  setNames(lapply(names(OUTCOME_HANDLING), function(k) o[[k]] %||% OUTCOME_HANDLING[[k]][1]), names(OUTCOME_HANDLING))
}
check_outcome_handling <- function(spec) {
  e <- character(); add <- function(...) e <<- c(e, sprintf(...))
  o <- spec$question$outcome
  for (k in names(OUTCOME_HANDLING)) {
    v <- o[[k]]
    if (!is.null(v) && !(is.character(v) && length(v) == 1 && v %in% OUTCOME_HANDLING[[k]]))
      add("question.outcome.%s: invalid value %s (expected one of %s)", k, paste(format(unlist(v)), collapse = ","),
          paste(OUTCOME_HANDLING[[k]], collapse = ", "))
  }
  if (length(e)) return(e)
  oh <- outcome_handling_of(spec)
  if (oh$date_basis == "report" && (oh$missing_onset != "exclude" || oh$recent_days != "trim"))
    add("question.outcome: counting by report date needs missing_onset: exclude and recent_days: trim (onset dates are not used)")
  a <- spec$model$adjustment
  if (!is.null(a)) {
    if (!is.list(a) || is.null(names(a))) return(c(e, "model.adjustment: must be a map"))
    unknown <- setdiff(names(a), names(ADJUSTMENT_RULES))
    if (length(unknown)) add("model.adjustment: unknown key(s) %s", paste(unknown, collapse = ", "))
    for (k in intersect(names(a), names(ADJUSTMENT_RULES))) {
      v <- a[[k]]; rg <- ADJUSTMENT_RULES[[k]]
      int_needed <- k != "delay_drift_days"
      if (!(is.numeric(v) && length(v) == 1 && is.finite(v) && (!int_needed || v == round(v)) && v >= rg[1] && v <= rg[2]))
        add("model.adjustment.%s: must be %s in [%s, %s]", k, if (int_needed) "an integer" else "a number", format(rg[1]), format(rg[2]))
    }
  }
  e
}

# ---- hypothesis (optional; v0.8) ----------------------------------------------
# hypothesis:
#   id: H1                 letters, digits, _ and -
#   version: 1             integer >= 1; > 1 only as a revision
#   statement: "..."       the expectation in words
#   rationale: "..."       where it comes from (earlier data, a model, expert judgement)
#   parameter: growth_rate the estimand of the question (only growth_rate is implemented)
#   region: {at_least: x} | {at_most: x} | {between: [a, b]} | {outside: [a, b]}   r per day, within [-1, 1]
#   revises: H1@1          required when version > 1: the version it replaces (same id, version - 1)
#   accounts_for: [run ids]  required with revises: every earlier run of this hypothesis (checked by Z3)
HYP_KINDS <- c(at_least = 1L, at_most = 2L, between = 3L, outside = 4L)
R_PLAUSIBLE <- c(-1, 1)
normalise_region <- function(region) {
  k <- intersect(names(region), names(HYP_KINDS))
  if (length(k) != 1) return(NULL)
  v <- suppressWarnings(as.numeric(unlist(region[[k]])))
  if (k %in% c("at_least", "at_most")) { if (length(v) != 1 || !is.finite(v)) return(NULL); v <- c(v, v) }
  else if (length(v) != 2 || any(!is.finite(v)) || v[1] >= v[2]) return(NULL)
  list(kind = k, code = unname(HYP_KINDS[[k]]), a = v[1], b = v[2])
}
region_text <- function(reg) switch(reg$kind,
  at_least = sprintf("r >= %s per day", format(reg$a)), at_most = sprintf("r <= %s per day", format(reg$a)),
  between = sprintf("%s <= r <= %s per day", format(reg$a), format(reg$b)),
  outside = sprintf("r < %s or r > %s per day", format(reg$a), format(reg$b)))
# share of the plausible range [-1, 1] that would contradict the hypothesis: its empirical content
region_content <- function(reg) {
  inside <- switch(reg$kind, at_least = R_PLAUSIBLE[2] - reg$a, at_most = reg$a - R_PLAUSIBLE[1],
                   between = reg$b - reg$a, outside = diff(R_PLAUSIBLE) - (reg$b - reg$a))
  round(1 - inside / diff(R_PLAUSIBLE), 4)
}
check_hypothesis <- function(h) {
  if (is.null(h)) return(character())
  e <- character(); add <- function(...) e <<- c(e, sprintf(...))
  if (!is.list(h)) return("hypothesis: must be a map")
  str1 <- function(x) is.character(x) && length(x) == 1 && nzchar(x)
  if (!str1(h$id) || !grepl("^[A-Za-z0-9_-]+$", h$id)) add("hypothesis.id: letters, digits, _ and - only")
  if (!(is.numeric(h$version) && length(h$version) == 1 && h$version >= 1 && h$version == round(h$version))) add("hypothesis.version: integer >= 1")
  if (!str1(h$statement)) add("hypothesis.statement: missing")
  if (!str1(h$rationale)) add("hypothesis.rationale: missing (where does the expectation come from?)")
  if (!identical(h$parameter, "growth_rate")) add("hypothesis.parameter: only growth_rate is implemented")
  reg <- if (is.list(h$region)) normalise_region(h$region) else NULL
  if (is.null(reg)) add("hypothesis.region: exactly one of at_least: x, at_most: x, between: [a, b] or outside: [a, b], with a < b")
  else if (reg$a < R_PLAUSIBLE[1] || reg$b > R_PLAUSIBLE[2]) add("hypothesis.region: bounds must lie within [-1, 1] per day")
  v <- if (is.numeric(h$version)) h$version else 1
  if (v > 1 || !is.null(h$revises)) {
    if (!str1(h$revises) || !identical(h$revises, sprintf("%s@%d", h$id, as.integer(v) - 1L)))
      add("hypothesis.revises: a version > 1 must revise %s@%d", h$id %||% "<id>", as.integer(v) - 1L)
    if (!length(h$accounts_for) || !is.character(unlist(h$accounts_for)))
      add("hypothesis.accounts_for: a revision lists the runs it accounts for")
  }
  e
}
`%||%` <- function(a, b) if (is.null(a)) b else a

# ---- code identity and manifest --------------------------------------------
code_files <- function() {
  f <- c("run_pipeline.R", "contracts.yaml", "dictionary.yaml",
         list.files("framework", recursive = TRUE, full.names = TRUE),
         list.files("skills", recursive = TRUE, full.names = TRUE))
  sort(f[file.exists(f) & !grepl("(^|/)tests/fixtures/|(^|/)__pycache__/", f)])
}
code_hashes <- function() { f <- code_files(); as.list(setNames(md5(f), f)) }
code_digest <- function(h = code_hashes()) {
  tmp <- tempfile(); writeLines(paste(names(h), unlist(h)), tmp); on.exit(unlink(tmp)); md5(tmp)
}
git_identity <- function() {
  commit <- tryCatch(suppressWarnings(system2("git", c("rev-parse", "HEAD"), stdout = TRUE, stderr = FALSE)),
                     error = function(e) character())
  dirty <- tryCatch(length(suppressWarnings(system2("git", c("status", "--porcelain", "--", "."),
                                                    stdout = TRUE, stderr = FALSE))) > 0,
                    error = function(e) NA)
  list(commit = if (length(commit)) commit[1] else NA, dirty = dirty)
}
package_versions <- function(pkgs = c("yaml", "jsonlite", "ggplot2"))
  as.list(setNames(vapply(pkgs, function(p) tryCatch(as.character(packageVersion(p)), error = function(e) NA_character_), ""), pkgs))

outputs_digest <- function(run_dir, stage) {
  d <- file.path(run_dir, stage$dir)
  rel <- sort(list.files(d, recursive = TRUE, all.files = TRUE, no.. = TRUE))
  rel <- rel[rel != "validation.json"]
  as.list(setNames(md5(file.path(d, rel)), rel))
}

# formal results of one set (run_dir/formal/<set>.{smt2,out,json}) and, where the set has one,
# its semantic results (run_dir/semantic/<set>.{kg.nt,report.ttl,json}). Because stage records,
# integrity checks, checkpoints and approvals all bind this digest, the OWL/SHACL results are
# bound exactly like the Z3 results.
SEMANTIC_FILES <- c(".kg.nt", ".report.ttl", ".json")
formal_digest <- function(run_dir, set) {
  f <- file.path(run_dir, "formal", paste0(set, c(".smt2", ".out", ".json")))
  d <- as.list(setNames(ifelse(file.exists(f), md5(f), "missing"), basename(f)))
  s <- file.path(run_dir, "semantic", paste0(set, SEMANTIC_FILES))
  if (any(file.exists(s))) d <- c(d, as.list(setNames(ifelse(file.exists(s), md5(s), "missing"), paste0("semantic/", basename(s)))))
  d
}

# ---- semantic result check (OWL 2 RL + SHACL, framework/semantic/check.py) ----
# Same rules as check_formal: exit code, fresh nonce, every required check present and passed,
# and the consistency guard first.
check_semantic <- function(run_dir, set, required, nonce, exit_code) {
  p <- file.path(run_dir, "semantic", paste0(set, ".json"))
  errs <- character()
  if (exit_code == 127) return(sprintf("semantic checker could not run (python3 with rdflib, pyshacl, owlrl, pyyaml needed)"))
  if (exit_code != 0) errs <- c(errs, sprintf("semantic checker exit code %d", exit_code))
  if (!file.exists(p)) return(c(errs, sprintf("semantic/%s.json missing", set)))
  v <- tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(v)) return(c(errs, sprintf("semantic/%s.json is not valid JSON", set)))
  if (!identical(v$set, set)) errs <- c(errs, "semantic result belongs to another set")
  if (!identical(v$nonce, nonce)) errs <- c(errs, "semantic result is stale (nonce mismatch)")
  if (length(v$errors)) errs <- c(errs, paste("semantic errors:", paste(unlist(v$errors), collapse = " | ")))
  ch <- v$checks
  if (!length(ch)) return(c(errs, "no semantic checks run"))
  ids <- vapply(ch, function(o) o$id %||% "", "")
  ok <- vapply(ch, function(o) isTRUE(o$passed), TRUE)
  if (!isTRUE(v$passed)) errs <- c(errs, "semantic verdict is not passed")
  if (any(!ok)) errs <- c(errs, paste("shapes not satisfied:", paste(sprintf("%s (%s)", ids[!ok],
      vapply(ch[!ok], function(o) substr(unlist(o$messages)[1] %||% "", 1, 140), "")), collapse = ", ")))
  missing <- setdiff(unlist(required), ids)
  if (length(missing)) errs <- c(errs, paste("required semantic checks absent:", paste(missing, collapse = ", ")))
  if (!identical(ids[1], "graph_consistent")) errs <- c(errs, "first semantic check must be the consistency guard graph_consistent")
  errs
}

# ---- components that an evaluation run may switch off (architecture.yaml: toggle) ----
COMPONENT_TOGGLES <- c("contract_check", "validator", "z3", "semantic", "integrity")
# the configuration recorded in a manifest; a manifest without one (v0.3 and earlier) had everything on
components_of <- function(manifest) {
  on <- setNames(rep(TRUE, length(COMPONENT_TOGGLES)), COMPONENT_TOGGLES)
  for (n in intersect(names(manifest$components), COMPONENT_TOGGLES)) on[[n]] <- isTRUE(manifest$components[[n]])
  on
}

# python3, or on Windows python (where "python3" is often only the Microsoft Store stub)
python_cmd <- function() {
  for (p in c("python3", "python")) {
    w <- Sys.which(p)
    if (nzchar(w) && !(IS_WINDOWS && grepl("WindowsApps", normalizePath(w, mustWork = FALSE), fixed = TRUE))) return(p)
  }
  ""
}
python_path <- function() { p <- python_cmd(); if (nzchar(p)) Sys.which(p) else "" }
semantic_ready <- function() {
  if (!nzchar(python_path())) return(FALSE)
  code <- suppressWarnings(system2(python_cmd(), c("-c", shQuote("import rdflib, pyshacl, owlrl, yaml")), stdout = FALSE, stderr = FALSE))
  identical(as.integer(code), 0L)
}

# ---- formal result check: like validation, exit code alone is never enough ----
check_formal <- function(run_dir, set, required, nonce, exit_code) {
  p <- file.path(run_dir, "formal", paste0(set, ".json"))
  errs <- character()
  if (exit_code != 0) errs <- c(errs, sprintf("prover exit code %d", exit_code))
  if (!file.exists(p)) return(c(errs, sprintf("formal/%s.json missing", set)))
  v <- tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(v)) return(c(errs, sprintf("formal/%s.json is not valid JSON", set)))
  if (!identical(v$set, set)) errs <- c(errs, "formal result belongs to another set")
  if (!identical(v$nonce, nonce)) errs <- c(errs, "formal result is stale (nonce mismatch)")
  if (length(v$errors)) errs <- c(errs, paste("prover errors:", paste(unlist(v$errors), collapse = " | ")))
  ob <- v$obligations
  if (!length(ob)) return(c(errs, "no obligations discharged"))
  ids <- vapply(ob, function(o) o$id %||% "", "")
  ok  <- vapply(ob, function(o) isTRUE(o$passed) && identical(o$got, o$expect), TRUE)
  if (!isTRUE(v$passed)) errs <- c(errs, "formal verdict is not passed")
  if (any(!ok)) errs <- c(errs, paste("obligations not discharged:", paste(sprintf("%s (expected %s, got %s)", ids[!ok],
      vapply(ob[!ok], function(o) o$expect %||% "?", ""), vapply(ob[!ok], function(o) o$got %||% "?", "")), collapse = ", ")))
  missing <- setdiff(unlist(required), ids)
  if (length(missing)) errs <- c(errs, paste("required obligations absent:", paste(missing, collapse = ", ")))
  if (!identical(ids[1], "facts_consistent")) errs <- c(errs, "first obligation must be the vacuity guard facts_consistent")
  errs
}

# ---- structural output check (harness, independent of the stage validator) --
check_outputs <- function(run_dir, stage) {
  errs <- character()
  for (fname in names(stage$outputs)) {
    p <- file.path(run_dir, stage$dir, fname)
    if (!file.exists(p) || file.size(p) == 0) { errs <- c(errs, sprintf("%s missing or empty", fname)); next }
    cols <- unlist(stage$outputs[[fname]])
    if (length(cols)) {
      got <- names(read.csv(p, nrows = 1, check.names = FALSE))
      if (!identical(got, cols)) errs <- c(errs, sprintf("%s columns [%s] != contract [%s]", fname,
                                                          paste(got, collapse = ","), paste(cols, collapse = ",")))
    } else if (grepl("\\.json$", fname)) {
      if (inherits(try(fromJSON(p), silent = TRUE), "try-error")) errs <- c(errs, sprintf("%s is not valid JSON", fname))
    }
  }
  errs
}

# ---- validation result check: exit code alone is never enough --------------
check_validation <- function(run_dir, stage, nonce, exit_code) {
  p <- file.path(run_dir, stage$dir, "validation.json")
  errs <- character()
  if (exit_code != 0) errs <- c(errs, sprintf("validator exit code %d", exit_code))
  if (!file.exists(p)) return(c(errs, "validation.json missing"))
  v <- tryCatch(fromJSON(p, simplifyVector = FALSE), error = function(e) NULL)
  if (is.null(v)) return(c(errs, "validation.json is not valid JSON"))
  if (!identical(v$stage, stage$name)) errs <- c(errs, "validation.json belongs to another stage")
  if (!identical(v$nonce, nonce)) errs <- c(errs, "validation.json is stale (nonce mismatch)")
  checks <- v$checks
  if (!length(checks)) return(c(errs, "validation.json has no checks"))
  ids <- vapply(checks, function(k) k$id %||% "", "")
  ok  <- vapply(checks, function(k) isTRUE(k$passed), TRUE)
  if (!isTRUE(v$passed)) errs <- c(errs, "verdict is not passed")
  if (isTRUE(v$passed) && !all(ok)) errs <- c(errs, "verdict passed contradicts failing checks")
  if (any(!ok)) errs <- c(errs, paste("failed checks:", paste(ids[!ok], collapse = ", ")))
  missing <- setdiff(unlist(stage$required_checks), ids)
  if (length(missing)) errs <- c(errs, paste("required checks absent:", paste(missing, collapse = ", ")))
  errs
}
