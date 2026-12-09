# Helper for stage validators. Usage inside skills/<stage>/scripts/validate.R:
#   source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
#   V <- validator("clean")            # reads <spec> <run_dir> from the command line
#   V$check("raw_rows_reconciled", ok, "detail")
#   V$finish()
#
# Principle: a validator recomputes from upstream artifacts. It never trusts
# counts or claims that the stage reports about itself.

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
`%||%` <- function(a, b) if (is.null(a)) b else a

validator <- function(stage, dir_name = NULL) {
  args <- commandArgs(trailingOnly = TRUE)
  spec <- read_yaml(args[1]); run_dir <- args[2]
  contracts <- read_yaml(file.path(Sys.getenv("EPI_ROOT", "."), "contracts.yaml"))
  st <- contracts$stages[[match(stage, vapply(contracts$stages, `[[`, "", "name"))]]
  dir <- file.path(run_dir, st$dir)
  checks <- list()
  env <- environment()
  check <- function(id, ok, detail = "") {
    ok <- tryCatch(isTRUE(ok), error = function(e) FALSE)
    assign("checks", c(get("checks", env), list(list(id = id, passed = ok, detail = as.character(detail)))), env)
    invisible(ok)
  }
  # guard: an error inside a check expression must fail that check, not crash the validator
  safe <- function(id, expr, detail = "") {
    res <- tryCatch(list(ok = isTRUE(expr), err = NULL), error = function(e) list(ok = FALSE, err = conditionMessage(e)))
    check(id, res$ok, if (is.null(res$err)) detail else paste("error:", res$err))
  }
  finish <- function() {
    ck <- get("checks", env)
    passed <- length(ck) > 0 && all(vapply(ck, `[[`, TRUE, "passed"))
    write_json(list(stage = stage, nonce = Sys.getenv("EPI_VALIDATION_NONCE"), passed = passed, checks = ck),
               file.path(dir, "validation.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
    quit(save = "no", status = if (passed) 0 else 1)
  }
  read_out <- function(file, ...) read.csv(file.path(run_dir, file), check.names = FALSE, ...)
  list(spec = spec, run_dir = run_dir, dir = dir, check = check, safe = safe, finish = finish,
       read = read_out, path = function(...) file.path(run_dir, ...))
}
