# SMT-LIB 2.6 helpers: value emitters, obligation parser, Z3 runner.
# Sourced by framework/formal/facts.R, framework/formal/prove.R and framework/check_requirements.R.
#
# Conventions used throughout the formal layer:
#   - dates are Int: days since 1970-01-01 (1970-01-05 is a Monday, see `monday` in core.smt2)
#   - reals are written as exact decimals (never scientific notation); infinity is never
#     written as a number: callers carry an explicit Bool flag instead
#   - strings use SMT-LIB 2.6 string literals ("" escapes a quote; non-ASCII as \u{hex})

smt_str <- function(x) {
  x <- enc2utf8(as.character(x))
  vapply(x, function(s) {
    cps <- utf8ToInt(s)
    if (anyNA(cps)) stop("invalid UTF-8 in string for SMT-LIB")
    out <- vapply(cps, function(cp) {
      if (cp == 34L) '""'
      else if (cp >= 32L && cp <= 126L && cp != 92L) intToUtf8(cp)
      else sprintf("\\u{%x}", cp)
    }, "")
    paste0('"', paste(out, collapse = ""), '"')
  }, "", USE.NAMES = FALSE)
}

smt_real <- function(x) {
  x <- as.numeric(x)
  if (any(!is.finite(x))) stop("smt_real: non-finite value; use an explicit flag")
  vapply(x, function(v) {
    s <- formatC(abs(v), format = "f", digits = 20)
    s <- sub("0+$", "", s); s <- sub("\\.$", ".0", s)
    if (v < 0) paste0("(- ", s, ")") else s
  }, "")
}

smt_int <- function(x) {
  x <- as.numeric(x)
  if (any(!is.finite(x)) || any(x != round(x))) stop("smt_int: not an integer")
  vapply(x, function(v) if (v < 0) sprintf("(- %.0f)", abs(v)) else sprintf("%.0f", v), "")
}

smt_bool <- function(x) ifelse(isTRUE(x), "true", "false")
smt_day  <- function(d) smt_int(as.integer(as.Date(d)))

# (or (= v "a") (= v "b") ...) ; empty set -> false
smt_member <- function(var, values, emit = smt_str) {
  if (!length(values)) return("false")
  terms <- paste0("(= ", var, " ", emit(values), ")")
  if (length(terms) == 1) terms else paste0("(or ", paste(terms, collapse = " "), ")")
}

# a total function of one Int argument given as a finite table, default elsewhere
smt_table_fun <- function(name, keys, values, emit_value, default, arg_sort = "Int", value_sort = "Int",
                          emit_key = smt_int) {
  body <- default
  if (length(keys)) for (i in rev(seq_along(keys)))
    body <- sprintf("(ite (= x %s) %s %s)", emit_key(keys[i]), emit_value(values[i]), body)
  sprintf("(define-fun %s ((x %s)) %s %s)", name, arg_sort, value_sort, body)
}

# (+ a b ...) with sane forms for 0 and 1 terms
smt_sum <- function(terms, zero = "0") {
  if (!length(terms)) zero else if (length(terms) == 1) terms else paste0("(+ ", paste(terms, collapse = " "), ")")
}

smt_and <- function(terms) {
  if (!length(terms)) "true" else if (length(terms) == 1) terms else paste0("(and ", paste(terms, collapse = " "), ")")
}

# ---- obligations declared in theory files ----------------------------------------------
# Each obligation is annotated as
#   ;; @obligation id=<id> kind=<consistency|theorem|instance|witness>
#   ;; @desc <one line>
# and followed by a (push 1) (echo "@obligation <id>") ... (check-sat) (pop 1) block.
OBLIGATION_KINDS <- c(consistency = "sat", theorem = "unsat", instance = "unsat", witness = "sat")

parse_obligations <- function(lines) {
  idx <- grep("^;;\\s*@obligation\\s", lines)
  if (!length(idx)) return(data.frame(id = character(), kind = character(), expect = character(), desc = character()))
  rows <- lapply(idx, function(i) {
    kv <- regmatches(lines[i], gregexpr("[a-z_]+=[^ ]+", lines[i]))[[1]]
    kv <- setNames(sub("^[a-z_]+=", "", kv), sub("=.*$", "", kv))
    desc <- if (i < length(lines) && grepl("^;;\\s*@desc\\s", lines[i + 1])) sub("^;;\\s*@desc\\s+", "", lines[i + 1]) else ""
    kind <- kv[["kind"]] %||% ""
    data.frame(id = kv[["id"]] %||% "", kind = kind, expect = unname(OBLIGATION_KINDS[kind]) %||% NA_character_, desc = desc)
  })
  do.call(rbind, rows)
}
`%||%` <- function(a, b) if (is.null(a) || (length(a) == 1 && is.na(a))) b else a

# structural check of a theory file: every annotation has a matching echo and one check-sat
lint_theory <- function(lines) {
  ob <- parse_obligations(lines); errs <- character()
  if (anyDuplicated(ob$id)) errs <- c(errs, paste("duplicate obligation ids:", paste(ob$id[duplicated(ob$id)], collapse = ", ")))
  bad_kind <- ob$id[is.na(ob$expect)]
  if (length(bad_kind)) errs <- c(errs, paste("unknown kind for:", paste(bad_kind, collapse = ", ")))
  echoes <- sub('^\\s*\\(echo "@obligation ([A-Za-z0-9_]+)"\\).*$', "\\1", grep('^\\s*\\(echo "@obligation ', lines, value = TRUE))
  if (!identical(echoes, ob$id)) errs <- c(errs, "annotations and echo lines differ (order or ids)")
  if (sum(grepl("^\\s*\\(check-sat\\)", lines)) != nrow(ob)) errs <- c(errs, "number of (check-sat) differs from number of obligations")
  errs
}

# On Windows, winget installs Z3 without putting it on PATH; scripts run on their own
# (framework/learn.R status) do not source framework/lib.R, so look for it here as well.
if (.Platform$OS.type == "windows" && !nzchar(Sys.which("z3"))) local({
  la <- Sys.getenv("LOCALAPPDATA")
  d <- c(file.path(la, "Microsoft", "WinGet", "Links"),
         Sys.glob(file.path(la, "Microsoft", "WinGet", "Packages", "Microsoft.Z3_*", "*", "bin")))
  d <- d[dir.exists(d)]
  if (length(d)) Sys.setenv(PATH = paste(c(Sys.getenv("PATH"), d), collapse = .Platform$path.sep))
})
z3_path <- function() Sys.which("z3")
z3_version <- function() {
  if (!nzchar(z3_path())) return(NA_character_)
  trimws(system2("z3", "--version", stdout = TRUE, stderr = TRUE)[1])
}

# Runs Z3 on a file. Returns list(status, lines). The per-check timeout is a command-line option
# (-t:<ms>) so that the SMT-LIB file itself stays solver-neutral.
run_z3 <- function(file, options = character(), hard_timeout = 600) {
  if (!nzchar(z3_path())) return(list(status = 127L, lines = "z3 not found on PATH"))
  out <- suppressWarnings(system2("z3", c(options, paste0("-T:", hard_timeout), shQuote(file)), stdout = TRUE, stderr = TRUE))
  list(status = attr(out, "status") %||% 0L, lines = out)
}

# Pairs "@obligation <id>" echo lines with the following sat/unsat/unknown line.
parse_z3_output <- function(lines) {
  res <- list(); errors <- grep("^\\(error", lines, value = TRUE); cur <- NULL
  for (ln in trimws(lines)) {
    if (startsWith(ln, "@obligation ")) { cur <- sub("^@obligation ", "", ln); res[[cur]] <- "no_result" }
    else if (!is.null(cur) && ln %in% c("sat", "unsat", "unknown", "timeout")) { res[[cur]] <- ln; cur <- NULL }
  }
  list(results = unlist(res), errors = errors)
}
