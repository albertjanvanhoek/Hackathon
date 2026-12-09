#!/usr/bin/env Rscript
# Checks every stage skill against framework/SKILL_STANDARD.md (the mechanical parts).
# Run from the epi-pipeline/ folder:  Rscript framework/lint_skills.R
source("framework/lib.R")
source("framework/formal/smt.R")
contracts <- load_contracts()
probes_src <- if (file.exists("tests/adversarial/probes.R")) readLines("tests/adversarial/probes.R") else character()
probe_ids <- sub('.*probe\\("([A-Za-z0-9_]+)".*', "\\1", grep('probe\\("', probes_src, value = TRUE))
probe_stage <- sub('.*stage = "([a-z_]+)".*', "\\1", grep('probe\\("', probes_src, value = TRUE))
sections <- c("Purpose", "Claims this output supports", "Inputs and outputs", "Method", "Assumptions",
              "Validator", "Formal obligations", "Failure probes", "Decisions", "Upgrade path")
problems <- character()
add <- function(skill, msg) problems <<- c(problems, sprintf("%-14s %s", skill, msg))

section_text <- function(md, title) {
  i <- match(paste("##", title), md); if (is.na(i)) return(character())
  j <- which(startsWith(md, "## ") & seq_along(md) > i)[1]
  md[(i + 1):(if (is.na(j)) length(md) else j - 1)]
}

# node shapes with a target in a SHACL Turtle file (helper shapes without a target are not checks)
targeted_shapes <- function(path) {
  ln <- readLines(path, warn = FALSE)
  starts <- grep("^epish:[A-Za-z0-9_]+ a sh:NodeShape", ln)
  ids <- sub("^epish:([A-Za-z0-9_]+) .*$", "\\1", ln[starts])
  ends <- c(starts[-1] - 1, length(ln))
  ids[vapply(seq_along(starts), function(i) any(grepl("sh:target", ln[starts[i]:ends[i]])), TRUE)]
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

  # formal obligations: listed in the contract, present in the theory, documented in SKILL.md
  th_path <- file.path("framework", "formal", "theory", paste0(st$name, ".smt2"))
  if (!file.exists(th_path)) add(sk, sprintf("missing formal theory %s", th_path)) else {
    th <- readLines(th_path); ob <- parse_obligations(th)
    for (e in lint_theory(th)) add(sk, paste("theory:", e))
    if (!length(st$formal)) add(sk, "contract lists no formal obligations")
    if (!identical(ob$id[1], "facts_consistent")) add(sk, "first obligation in the theory must be facts_consistent (vacuity guard)")
    fsec <- paste(section_text(md, "Formal obligations"), collapse = " ")
    for (id in unlist(st$formal)) {
      if (!id %in% ob$id) add(sk, sprintf("formal obligation '%s' not in %s", id, th_path))
      if (!grepl(paste0("`", id, "`"), fsec, fixed = TRUE)) add(sk, sprintf("Formal obligations section does not document `%s`", id))
    }
    extra <- setdiff(ob$id, unlist(st$formal))
    if (length(extra)) add(sk, paste("obligations in the theory but not required by the contract:", paste(extra, collapse = ", ")))
  }

  # semantic checks (v0.3): listed in the contract, defined (as targeted node shapes) in the set's
  # shapes files, documented in SKILL.md; graph_consistent first; no targeted shape left unrequired
  if (length(st$semantic)) {
    sem <- unlist(st$semantic)
    files <- file.path("framework", "semantic", "shapes", unique(c("protocol.ttl", paste0(st$name, ".ttl"))))
    if (!all(file.exists(files))) add(sk, paste("missing shapes file:", paste(files[!file.exists(files)], collapse = ", "))) else {
      targeted <- unlist(lapply(files, targeted_shapes))
      if (!identical(sem[1], "graph_consistent")) add(sk, "first semantic check must be graph_consistent (consistency guard)")
      for (id in setdiff(sem, "graph_consistent")) if (!id %in% targeted) add(sk, sprintf("semantic check '%s' is not a targeted node shape in %s", id, paste(basename(files), collapse = " + ")))
      extra <- setdiff(targeted, sem)
      if (length(extra)) add(sk, paste("targeted shapes not required by the contract:", paste(extra, collapse = ", ")))
      fsec <- paste(section_text(md, "Formal obligations"), collapse = " ")
      for (id in sem) if (!grepl(paste0("`", id, "`"), fsec, fixed = TRUE)) add(sk, sprintf("Formal obligations section does not document semantic check `%s`", id))
    }
  }

  listed <- sub("^- `([A-Za-z0-9_]+)`.*", "\\1", grep("^- `", section_text(md, "Failure probes"), value = TRUE))
  if (!length(listed)) add(sk, "no failure probes listed")
  unknown <- setdiff(listed, probe_ids)
  if (length(unknown)) add(sk, paste("failure probes not found in tests/adversarial/probes.R:", paste(unknown, collapse = ", ")))
  if (!any(probe_stage == st$name)) add(sk, "no probe in tests/adversarial/probes.R is tagged with this stage")
  claims <- paste(section_text(md, "Claims this output supports"), collapse = " ")
  if (!grepl("must not", claims, ignore.case = TRUE)) add(sk, "Claims section must state what the output must not be used to claim")
}

# theories that do not belong to a stage
for (set in c("spec", "requirements", "architecture")) {
  th <- readLines(file.path("framework", "formal", "theory", paste0(set, ".smt2"))); ob <- parse_obligations(th)
  for (e in lint_theory(th)) add(set, paste("theory:", e))
  if (set == "spec" && !setequal(ob$id, unlist(contracts$formal_spec))) add(set, "contracts.yaml formal_spec differs from theory/spec.smt2")
}

if (length(problems)) { cat("SKILL LINT FAILED\n", paste0(" - ", problems, "\n"), sep = ""); quit(save = "no", status = 1) }
cat(sprintf("Skill lint passed: %d stage skills meet the standard; formal theories and semantic shapes well formed.\n", length(contracts$stages)))
