#!/usr/bin/env Rscript
# Review notes from the dashboard, for the agent (and humans) on the command line.
# Run from the epi-pipeline/ folder.
#
#   Rscript dashboard/notes.R list [--all]                  open and in-progress notes (or all)
#   Rscript dashboard/notes.R show <id>                     one note in full
#   Rscript dashboard/notes.R start <id>                    mark in_progress
#   Rscript dashboard/notes.R resolve <id> --status done|wontfix --response "what was done" [--files a,b]
#
# Notes live in feedback/notes/<id>.json and are shown in the dashboard's Notes tab.
suppressPackageStartupMessages(library(jsonlite))
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0) b else a
dir <- file.path("feedback", "notes")
args <- commandArgs(trailingOnly = TRUE)
opt <- function(flag) { i <- match(flag, args); if (is.na(i) || i == length(args)) NULL else args[i + 1] }
path <- function(id) file.path(dir, paste0(id, ".json"))
load <- function(id) { if (!file.exists(path(id))) stop("no note ", id); fromJSON(path(id), simplifyVector = FALSE) }
save <- function(n) { n$updated <- format(Sys.time(), "%Y-%m-%dT%H:%M:%S"); write_json(n, path(n$id), auto_unbox = TRUE, pretty = TRUE, null = "null") }
target <- function(n) { t <- n$target; if (!length(t)) "general" else paste(names(t), unlist(t), sep = "=", collapse = " ") }

cmd <- args[1] %||% "list"
if (cmd == "list") {
  f <- list.files(dir, pattern = "\\.json$", full.names = TRUE)
  notes <- lapply(f, fromJSON, simplifyVector = FALSE)
  if (!"--all" %in% args) notes <- Filter(function(n) n$status %in% c("open", "in_progress"), notes)
  if (!length(notes)) { cat("No open notes.\n"); quit(save = "no") }
  for (n in notes[order(vapply(notes, `[[`, "", "created"))])
    cat(sprintf("%s  [%s] %s  (%s)\n    %s\n", n$id, n$status, n$kind, target(n), gsub("\n", "\n    ", n$text)))
} else if (cmd == "show") {
  cat(toJSON(load(args[2]), auto_unbox = TRUE, pretty = TRUE), "\n")
} else if (cmd == "start") {
  n <- load(args[2]); n$status <- "in_progress"; save(n); cat("in_progress:", n$id, "\n")
} else if (cmd == "resolve") {
  n <- load(args[2])
  st <- opt("--status") %||% "done"
  if (!st %in% c("done", "wontfix", "open", "in_progress")) stop("--status must be done, wontfix, open or in_progress")
  n$status <- st
  n$response <- opt("--response") %||% n$response %||% ""
  if (!is.null(opt("--files"))) n$changed_files <- as.list(strsplit(opt("--files"), ",")[[1]])
  save(n); cat(st, ":", n$id, "\n")
} else stop("unknown command: ", cmd)
