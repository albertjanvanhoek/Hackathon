# Approving a paused checkpoint: the checks and the record, shared by the two human-only routes.
#
#   1. framework/approve.R      the human types the stage name in their own terminal
#   2. the dashboard's button   the human types the approval PIN they chose in their own terminal
#                               when they started the dashboard (dashboard/start.R)
#
# Both write <run_dir>/approvals/<stage>.json binding the approval to the hashes of the input data,
# spec, pipeline code, the reviewed stage outputs and the stage's Z3 results. Any later change to
# those invalidates it (run_pipeline.R --resume refuses).
#
# The PIN is never written to disk: only a salted hash, held in the dashboard process's memory
# (R options), lives as long as that process. Five wrong PINs lock dashboard approvals until the
# dashboard is restarted. Like the terminal confirmation this is a practical barrier against an
# agent approving its own work, not authentication: the approver's name is not verified.
# Sourced after framework/lib.R. Agents never call approval_write() or approve_with_pin() (TOOL_POLICY.md).

PIN_MAX_FAILS <- 5L

# NULL when the run can be approved now, otherwise the reason it cannot. `now` are the hashes that
# will be recorded, so what was checked is exactly what the approval binds.
approval_problem <- function(run_dir, stage_name, now) {
  if (!file.exists(file.path(run_dir, "manifest.json"))) return("not a run folder")
  status <- fromJSON(file.path(run_dir, "run_status.json"))
  cp_path <- file.path(run_dir, "checkpoints", paste0(stage_name, ".json"))
  if (!identical(status$status, "paused") || !file.exists(cp_path)) return(sprintf("run is not paused at a checkpoint for '%s'", stage_name))
  if (tail(status$completed_stages, 1) != stage_name) return(sprintf("run is paused at '%s', not '%s'", tail(status$completed_stages, 1), stage_name))
  if (file.exists(file.path(run_dir, "approvals", paste0(stage_name, ".json")))) return(sprintf("'%s' is already approved", stage_name))
  manifest <- fromJSON(file.path(run_dir, "manifest.json"), simplifyVector = FALSE)
  if (now$raw_md5 != manifest$raw_md5 || now$spec_md5 != manifest$spec_md5) return("input data or spec changed since the run started")
  if (!same_json(fromJSON(cp_path, simplifyVector = FALSE)$hashes, now)) return("artifacts changed since the checkpoint was created; start a new run")
  NULL
}

approval_hashes <- function(run_dir, stage_name)
  list(raw_md5 = md5(file.path(run_dir, "input", "raw.csv")),
       spec_md5 = md5(file.path(run_dir, "input", "spec.yaml")),
       code_digest = code_digest(),
       outputs = outputs_digest(run_dir, stage_of(load_contracts(), stage_name)),
       formal = formal_digest(run_dir, stage_name))

approval_write <- function(run_dir, stage_name, by, note, method, now) {
  dir.create(file.path(run_dir, "approvals"), showWarnings = FALSE)
  write_json(list(stage = stage_name, approver = by, note = note %||% "",
                  time = format(Sys.time(), "%Y-%m-%dT%H:%M:%S%z"),
                  method = method, hashes = now),
             file.path(run_dir, "approvals", paste0(stage_name, ".json")), auto_unbox = TRUE, pretty = TRUE)
}

# ---- the dashboard route ---------------------------------------------------------------------
pin_hash <- function(pin, salt) digest::digest(paste0(salt, ":", pin), algo = "sha256", serialize = FALSE)
pin_salt <- function() paste(sample(c(letters, LETTERS, 0:9), 24, replace = TRUE), collapse = "")

# Asks the human for a PIN at their terminal (twice) and keeps its hash in this process.
# Returns TRUE when a PIN was set; FALSE without a terminal or when the human skips it.
pin_from_terminal <- function() {
  options(epi.approval_pin = NULL, epi.approval_fails = 0L)
  ask <- function(prompt) { term <- human_terminal(); if (is.null(term)) NULL else ask_human(term, prompt) }
  first <- ask(paste0("\nChoose an approval PIN for this dashboard session (at least 4 characters),\n",
                      "or press Enter to approve only with framework/approve.R: "))
  if (is.null(first)) { cat("No terminal: approving in the dashboard is off for this session.\n"); return(FALSE) }
  if (!nzchar(first)) { cat("No PIN chosen: approving in the dashboard is off for this session.\n"); return(FALSE) }
  if (nchar(first) < 4) { cat("Too short: approving in the dashboard is off for this session.\n"); return(FALSE) }
  if (!identical(ask("Type the PIN again: "), first)) { cat("The two PINs differ: approving in the dashboard is off for this session.\n"); return(FALSE) }
  salt <- pin_salt()
  options(epi.approval_pin = list(salt = salt, hash = pin_hash(first, salt)))
  cat("PIN set. It is kept only in this dashboard's memory; restart the dashboard to choose another.\n")
  TRUE
}

pin_state <- function() {
  if (is.null(getOption("epi.approval_pin"))) "off"
  else if ((getOption("epi.approval_fails") %||% 0L) >= PIN_MAX_FAILS) "locked"
  else "on"
}

# list(ok = TRUE/FALSE, message = "...")
approve_with_pin <- function(run_dir, stage_name, by, note, pin) {
  no <- function(...) list(ok = FALSE, message = sprintf(...))
  state <- pin_state()
  if (state == "off") return(no("approving in the dashboard is off: start the dashboard from your own terminal and choose a PIN"))
  if (state == "locked") return(no("%d wrong PINs: approving in the dashboard is locked until the dashboard is restarted", PIN_MAX_FAILS))
  if (!is.character(by) || !nzchar(trimws(by))) return(no("your name is required"))
  p <- getOption("epi.approval_pin")
  if (!is.character(pin) || length(pin) != 1 || !identical(pin_hash(pin, p$salt), p$hash)) {
    fails <- (getOption("epi.approval_fails") %||% 0L) + 1L
    options(epi.approval_fails = fails)
    return(no("wrong PIN (%d of %d tries left)", PIN_MAX_FAILS - fails, PIN_MAX_FAILS))
  }
  if (!file.exists(file.path(run_dir, "checkpoints", paste0(stage_name, ".json")))) return(no("run is not paused at a checkpoint for '%s'", stage_name))
  now <- approval_hashes(run_dir, stage_name)
  why <- approval_problem(run_dir, stage_name, now)
  if (!is.null(why)) return(no("%s", why))
  approval_write(run_dir, stage_name, trimws(by), note, "dashboard PIN confirmation (name not authenticated)", now)
  list(ok = TRUE, message = sprintf("approved '%s'", stage_name))
}
