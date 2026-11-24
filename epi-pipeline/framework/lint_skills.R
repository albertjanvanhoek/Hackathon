#!/usr/bin/env Rscript
# Checks every stage skill against framework/SKILL_STANDARD.md (the mechanical parts).
# Run from the epi-pipeline/ folder:  Rscript framework/lint_skills.R
source("framework/lib.R")
contracts <- load_contracts()
probes_src <- if (file.exists("tests/adversarial/probes.R")) readLines("tests/adversarial/probes.R") else character()
probe_ids <- sub('.*probe\\("([A-Za-z0-9_]+)".*', "\\1", grep('probe\\("', probes_src, value = TRUE))
probe_stage <- sub('.*stage = "([a-z_]+)".*', "\\1", grep('probe\\("', probes_src, value = TRUE))
sections <- c("Purpose", "Claims this output supports", "Inputs and outputs", "Method", "Assumptions",
              "Validator", "Failure probes", "Decisions", "Upgrade path")
problems <- character()
add <- function(skill, msg) problems <<- c(problems, sprintf("%-14s %s", skill, msg))

section_text <- function(md, title) {
  i <- match(paste("##", title), md); if (is.na(i)) return(character())
  j <- which(startsWith(md, "## ") & seq_along(md) > i)[1]
  md[(i + 1):(if (is.na(j)) length(md) else j - 1)]
}

for (st in contracts$stages) {
  sk <- basename(st$skill)
  files <- file.path(st$skill, c("SKILL.md", "scripts/run.R", "scripts/validate.R"))
  if (!all(file.exists(files))) { add(sk, paste("missing:", paste(files[!file.exists(files)], collapse = ", "))); next }
  md <- readLines(files[1])
  fm <- md[2:(which(md == "---")[2] - 1)]
  get_fm <- function(k) sub(paste0("^", k, ":\\s*"), "", grep(paste0("^", k, ":"), fm, value = TRUE))
  if (!identical(get_fm("name"), sk)) add(sk, "frontmatter name must equal the folder name")
  if (!length(get_fm("description")) || nchar(get_fm("description")) < 30) add(sk, "frontmatter description missing or too short")
  if (!identical(get_fm("stage"), st$name)) add(sk, sprintf("frontmatter stage must be '%s'", st$name))
  pos <- match(paste("##", sections), md)
  if (anyNA(pos)) add(sk, paste("missing sections:", paste(sections[is.na(pos)], collapse = "; ")))
  else if (is.unsorted(pos)) add(sk, "sections out of order")

  val_sec <- paste(section_text(md, "Validator"), collapse = " ")
  vsrc <- paste(readLines(files[3]), collapse = "\n")
  for (id in unlist(st$required_checks)) {
    if (!grepl(paste0("`", id, "`"), val_sec, fixed = TRUE)) add(sk, sprintf("Validator section does not document `%s`", id))
    if (!grepl(paste0('"', id, '"'), vsrc, fixed = TRUE)) add(sk, sprintf("validate.R does not emit check '%s'", id))
  }
  if (!grepl("framework/validator.R|\"framework\", \"validator.R\"", vsrc) || !grepl("V$finish()", vsrc, fixed = TRUE))
    add(sk, "validate.R must use framework/validator.R and end with V$finish()")

  listed <- sub("^- `([A-Za-z0-9_]+)`.*", "\\1", grep("^- `", section_text(md, "Failure probes"), value = TRUE))
  if (!length(listed)) add(sk, "no failure probes listed")
  unknown <- setdiff(listed, probe_ids)
  if (length(unknown)) add(sk, paste("failure probes not found in tests/adversarial/probes.R:", paste(unknown, collapse = ", ")))
  if (!any(probe_stage == st$name)) add(sk, "no probe in tests/adversarial/probes.R is tagged with this stage")
  claims <- paste(section_text(md, "Claims this output supports"), collapse = " ")
  if (!grepl("must not", claims, ignore.case = TRUE)) add(sk, "Claims section must state what the output must not be used to claim")
}

if (length(problems)) { cat("SKILL LINT FAILED\n", paste0(" - ", problems, "\n"), sep = ""); quit(save = "no", status = 1) }
cat(sprintf("Skill lint passed: %d stage skills meet the standard.\n", length(contracts$stages)))
