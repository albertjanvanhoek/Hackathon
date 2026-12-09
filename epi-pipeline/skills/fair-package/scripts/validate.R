#!/usr/bin/env Rscript
# Validator for fair-package: recomputes from the crate itself and compares with the run folder.
# Does not reuse run.R (its own list of required content, its own checksum code).
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("package")
spec <- V$spec; root <- Sys.getenv("EPI_ROOT", ".")
contracts <- yaml::read_yaml(file.path(root, "contracts.yaml"))
crate <- V$path("06_package", "crate")
meta <- jsonlite::fromJSON(file.path(crate, "ro-crate-metadata.json"), simplifyVector = FALSE)
g <- meta[["@graph"]]
ids <- vapply(g, function(e) e[["@id"]] %||% "", "")
byid <- setNames(g, ids)
types <- function(e) unlist(e[["@type"]])
# a reference property may be a single {"@id": ...} or a list of them
ids_of <- function(x) if (is.null(x)) character() else if (!is.null(x[["@id"]])) x[["@id"]] else vapply(x, function(e) e[["@id"]] %||% "", "")
files <- list.files(crate, recursive = TRUE, all.files = TRUE, no.. = TRUE)
file_ents <- Filter(function(e) "File" %in% types(e), g)
file_ids <- vapply(file_ents, `[[`, "", "@id")
sha <- function(p) { out <- system2(if (nzchar(Sys.which("sha256sum"))) "sha256sum" else "shasum",
                                    c(if (!nzchar(Sys.which("sha256sum"))) c("-a", "256"), shQuote(p)), stdout = TRUE)
                     strsplit(out[1], "[[:space:]]+")[[1]][1] }
md5 <- function(p) unname(tools::md5sum(p))
ROW <- c("input/raw.csv", "01_clean/clean.csv", "01_clean/ledger.csv", "01_clean/flags.csv")
stages <- vapply(contracts$stages, `[[`, "", "name"); prior <- stages[seq_len(match("package", stages) - 1)]
# Z3 may be disabled in an evaluation run (manifest.json components; architecture.yaml): its files are then not expected
Z3_ON <- { mf <- jsonlite::fromJSON(V$path("manifest.json"), simplifyVector = FALSE); !identical(mf$components$z3, FALSE) }

V$safe("metadata_is_rocrate_1_2", {
  refs <- character()
  walk <- function(x) { if (is.list(x)) { if (!is.null(x[["@id"]]) && length(x) == 1) refs <<- c(refs, x[["@id"]]); lapply(x, walk) } }
  for (e in g) for (k in setdiff(names(e), "@id")) walk(e[[k]])
  local <- refs[!grepl("^[a-z]+:", refs)]
  d <- byid[["ro-crate-metadata.json"]]
  identical(meta[["@context"]], "https://w3id.org/ro/crate/1.2/context") && !anyDuplicated(ids) &&
    identical(d$conformsTo[["@id"]], "https://w3id.org/ro/crate/1.2") && identical(d$about[["@id"]], "./") &&
    "Dataset" %in% types(byid[["./"]]) && all(local %in% ids)
}, "context, descriptor, unique ids, every local reference resolves")

V$safe("files_match_metadata", setequal(file_ids, setdiff(files, c("ro-crate-metadata.json", "ro-crate-preview.html"))) &&
         !anyDuplicated(file_ids), sprintf("%d files, %d File entities", length(files), length(file_ids)))

V$safe("checksums_recomputed", all(vapply(file_ents, function(e) {
  p <- file.path(crate, e[["@id"]])
  file.exists(p) && identical(e$sha256, sha(p)) && identical(as.numeric(e$contentSize), as.numeric(file.size(p)))
}, TRUE)))

V$safe("dictionary_covers_tables", {
  dd <- read.csv(file.path(crate, "00_protocol", "data_dictionary.csv"), colClasses = "character", na.strings = character(0))
  csvs <- files[grepl("\\.csv$", files)]
  all(vapply(csvs, function(t) {
    cols <- names(read.csv(file.path(crate, t), nrows = 1, check.names = FALSE, colClasses = "character"))
    vm <- ids_of(byid[[t]]$variableMeasured)
    names_vm <- vapply(vm, function(i) byid[[i]]$name %||% "", "")
    all(cols %in% dd$variable[dd$file == t]) && setequal(names_vm, cols) && all(vm %in% ids)
  }, TRUE))
})

V$safe("contents_complete", {
  must <- c("input/spec.yaml", "manifest.json", "log.jsonl", "README.md", "ro-crate-preview.html",
            "materials/run_pipeline.R", "materials/contracts.yaml", "materials/dictionary.yaml",
            if (Z3_ON) c("formal/verify.sh", file.path("formal/theory", list.files(file.path(root, "framework/formal/theory"), "\\.smt2$"))))
  run_side <- c("input/spec.yaml", "input/raw.csv", "input/ledger.jsonl", "manifest.json",
                unlist(lapply(contracts$stages[match(prior, stages)], function(st)
                  file.path(st$dir, c(names(st$outputs), "validation.json")))))
  run_side <- setdiff(run_side[file.exists(V$path(run_side))], ROW)
  all(must %in% files) && all(run_side %in% files) &&
    all(vapply(run_side, function(p) identical(md5(file.path(crate, p)), md5(V$path(p))), TRUE)) &&
    { lc <- readLines(file.path(crate, "log.jsonl")); lr <- readLines(V$path("log.jsonl"))   # the log grows after packaging
      length(lc) > 0 && length(lc) <= length(lr) && identical(lc, lr[seq_along(lc)]) }
}, "required files present; every shareable run file byte-identical; log.jsonl a prefix of the run log")

V$safe("row_level_policy", {
  inc <- identical(spec$fair$row_level_data, "include")
  present <- ROW[file.exists(V$path(ROW))]
  if (inc) all(present %in% files) else
    !any(present %in% files) && all(vapply(present, function(p) {
      e <- byid[[paste0("#withheld/", p)]]; !is.null(e) && identical(e$sha256, sha(V$path(p)))
    }, TRUE))
})

V$safe("provenance_complete", {
  ok_action <- function(id) { a <- byid[[id]]; !is.null(a) && "CreateAction" %in% types(a) && length(a$result) > 0 && !is.null(a$endTime) }
  apps <- sub("\\.json$", "", list.files(V$path("approvals"), "\\.json$"))
  all(vapply(prior, function(s) all(vapply(paste0("#action/", s, c("", "/validate", if (Z3_ON) "/formal")), ok_action, TRUE)), TRUE)) &&
    (!Z3_ON || ok_action("#action/spec/formal")) &&
    all(vapply(apps, function(s) !is.null(byid[[paste0("#approval/", s)]]) && "ReviewAction" %in% types(byid[[paste0("#approval/", s)]]), TRUE)) &&
    "https://w3id.org/ro/wfrun/process/0.5" %in% ids_of(byid[["./"]]$conformsTo) &&
    !is.null(byid[["https://w3id.org/ro/wfrun/process/0.5"]])
})

V$safe("formal_results_copied", {
  sets <- if (Z3_ON) c("spec", "learning", prior) else character()
  !(!Z3_ON && any(startsWith(files, "formal/"))) && all(vapply(sets, function(s) {
    f <- paste0("formal/", s, c(".smt2", ".out", ".json"))
    all(f %in% files) && all(md5(file.path(crate, f)) == md5(V$path(f))) &&
      isTRUE(jsonlite::fromJSON(file.path(crate, f[3]))$passed)
  }, TRUE))
})
V$finish()
