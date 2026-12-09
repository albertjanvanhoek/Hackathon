#!/usr/bin/env Rscript
# fair-package: run folder -> 06_package/crate/ (RO-Crate 1.2, Process Run Crate conventions)
#                           + 06_package/package_report.json
# The crate mirrors the run folder (same relative paths), adds the research materials
# (code, skills, contracts, dictionary schema), the Z3 theory and a verification script, and
# describes everything in ro-crate-metadata.json. v0.3: also the semantic layer (OWL ontology,
# SHACL shapes, the knowledge graph and SHACL report of every earlier semantic set) under semantic/. Row-level files are included only if
# spec$fair$row_level_data is "include"; otherwise they are described by checksum (withheld).
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
root <- Sys.getenv("EPI_ROOT", ".")
`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a
out <- file.path(run_dir, "06_package"); crate <- file.path(out, "crate")
unlink(crate, recursive = TRUE); dir.create(crate, recursive = TRUE)
rd <- function(...) file.path(run_dir, ...)
contracts <- read_yaml(file.path(root, "contracts.yaml"))
manifest <- fromJSON(rd("manifest.json"), simplifyVector = FALSE)
# components that ran (evaluation runs may disable some: manifest.json components; architecture.yaml)
TOGGLES <- c("contract_check", "validator", "z3", "semantic", "integrity")
ON <- setNames(vapply(TOGGLES, function(t) is.null(manifest$components) || !identical(manifest$components[[t]], FALSE), TRUE), TOGGLES)
Q <- fromJSON(rd("00_protocol", "question.json"), simplifyVector = FALSE)
dd <- read.csv(rd("00_protocol", "data_dictionary.csv"), colClasses = "character", na.strings = character(0))
fair <- spec$fair
ROW_LEVEL <- c("input/raw.csv", "01_clean/clean.csv", "01_clean/ledger.csv", "01_clean/flags.csv")
include_rows <- identical(fair$row_level_data, "include")
stages <- vapply(contracts$stages, `[[`, "", "name")
prior <- stages[seq_len(match("package", stages) - 1)]
stage_dir <- setNames(vapply(contracts$stages, `[[`, "", "dir"), stages)
FORMAL_SETS <- c("spec", "learning", prior)
SEMANTIC_SETS <- prior[vapply(contracts$stages[match(prior, stages)], function(st) length(st$semantic) > 0, TRUE)]
SEMANTIC_FILES <- c(".kg.nt", ".report.ttl", ".json")

sha256 <- function(p) {
  tool <- if (nzchar(Sys.which("sha256sum"))) "sha256sum" else c("shasum", "-a", "256")
  sub("\\s.*$", "", system2(tool[1], c(tool[-1], shQuote(p)), stdout = TRUE)[1])
}
put <- function(from, to) {                 # copy into the crate, keep the content byte-identical
  dir.create(dirname(file.path(crate, to)), recursive = TRUE, showWarnings = FALSE)
  if (!file.copy(from, file.path(crate, to), overwrite = TRUE)) stop("could not copy ", from)
  Sys.chmod(file.path(crate, to), "0644")
  to
}

# ---- 1. contents --------------------------------------------------------------------------
copied <- character(); withheld <- character()
run_files <- c("input/spec.yaml", "input/raw.csv", "input/ledger.jsonl", "manifest.json", "log.jsonl",
               file.path("stages", list.files(rd("stages"))), file.path("checkpoints", list.files(rd("checkpoints"))),
               file.path("approvals", list.files(rd("approvals"))),
               unlist(lapply(stage_dir[prior], function(d) file.path(d, list.files(rd(d), recursive = TRUE)))),
               file.path("formal", paste0(rep(FORMAL_SETS, each = 3), c(".smt2", ".out", ".json"))),
               file.path("semantic", paste0(rep(SEMANTIC_SETS, each = 3), SEMANTIC_FILES)))
for (f in run_files) {
  if (!file.exists(rd(f))) next
  if (f %in% ROW_LEVEL && !include_rows) { withheld <- c(withheld, f); next }
  copied <- c(copied, put(rd(f), f))
}
logs <- list.files(run_dir, pattern = "_(run|validate|formal)\\.log$")
logs <- logs[!startsWith(logs, stage_dir[["package"]])]
for (f in logs) copied <- c(copied, put(rd(f), file.path("logs", f)))

# research materials: the code and definitions that produced this run
material_src <- c("run_pipeline.R", "contracts.yaml", "dictionary.yaml",
                  file.path("framework", list.files(file.path(root, "framework"), recursive = TRUE, pattern = "\\.(R|md|py|json)$")),
                  file.path("skills", list.files(file.path(root, "skills"), recursive = TRUE)))
for (f in material_src) copied <- c(copied, put(file.path(root, f), file.path("materials", f)))
if (ON[["z3"]]) {
theory <- list.files(file.path(root, "framework", "formal", "theory"), pattern = "\\.smt2$")
for (f in theory) copied <- c(copied, put(file.path(root, "framework", "formal", "theory", f), file.path("formal", "theory", f)))

writeLines(c(
  "#!/bin/sh",
  "# Re-runs Z3 on every formal instance in this folder and compares the output with the",
  "# recorded output (<set>.out). Exit 0 if all are identical. Usage: sh formal/verify.sh",
  "cd \"$(dirname \"$0\")\" || exit 2",
  "command -v z3 >/dev/null 2>&1 || { echo 'z3 not found on PATH'; exit 2; }",
  "fail=0; tmp=$(mktemp)",
  "for f in *.smt2; do",
  "  set=${f%.smt2}",
  "  z3 -t:60000 \"$f\" > \"$tmp\" 2>&1",
  "  if cmp -s \"$tmp\" \"$set.out\"; then echo \"OK    $set\"; else echo \"DIFF  $set\"; fail=1; fi",
  "done",
  "rm -f \"$tmp\"; exit $fail"), file.path(crate, "formal", "verify.sh"))
copied <- c(copied, "formal/verify.sh")
writeLines(c(
  "# Z3 formalisation of this run", "",
  "- `theory/*.smt2`: the theory (shared definitions in `core.smt2`, the population predicate in `peco.smt2`, obligations per step).",
  "- `<set>.smt2`: self-contained SMT-LIB 2.6 instance per step (theory + facts extracted from this run + obligations).",
  "- `<set>.out`: Z3's output; `<set>.json`: per obligation the kind, the expected and the obtained result.",
  "- Kinds: `consistency` and `witness` expect `sat`; `theorem` and `instance` expect `unsat` (the negation is asserted).",
  "  Every set starts with `facts_consistent`, so no obligation holds vacuously.", "",
  sprintf("Recorded with %s. Re-check: `sh formal/verify.sh` (or `z3 -t:60000 formal/<set>.smt2`).", manifest$solver %||% "Z3"), "",
  "The package step's own obligations (this crate is complete, described and checksummed) are recorded in the",
  "run folder as `formal/package.*`: a crate cannot contain the checksums of its own verification."),
  file.path(crate, "formal", "README.md"))
copied <- c(copied, "formal/README.md")
}

# semantic layer: ontology, shapes, local JSON-LD context, verification script
if (ON[["semantic"]]) {
sem_src <- file.path(root, "framework", "semantic")
for (f in list.files(sem_src, recursive = TRUE, pattern = "\\.(ttl|jsonld)$"))
  copied <- c(copied, put(file.path(sem_src, f), file.path("semantic", f)))
writeLines(c(
  "#!/bin/sh",
  "# Re-runs every semantic set recorded in this folder (OWL 2 RL closure + SHACL) on the crate's own",
  "# files and compares the knowledge graph (byte for byte) and the per-check results with the recorded",
  "# ones. Needs python3 with rdflib, pyshacl, owlrl and pyyaml. Usage: sh semantic/verify.sh",
  "cd \"$(dirname \"$0\")/..\" || exit 2",
  "python3 -c 'import rdflib, pyshacl, owlrl, yaml' 2>/dev/null || { echo 'python3 with rdflib, pyshacl, owlrl, pyyaml needed'; exit 2; }",
  "tmp=$(mktemp -d); fail=0",
  "for f in semantic/*.json; do",
  "  set=$(basename \"$f\" .json)",
  "  python3 materials/framework/semantic/check.py \"$set\" input/spec.yaml . --assets=semantic --root=materials --out=\"$tmp\" >/dev/null 2>&1",
  "  if cmp -s \"$tmp/$set.kg.nt\" \"semantic/$set.kg.nt\" && python3 -c '",
  "import json, sys",
  "a, b = (json.load(open(p)) for p in sys.argv[1:])",
  "key = lambda r: (r[\"passed\"], [(c[\"id\"], c[\"focus_nodes\"], c[\"violations\"], c[\"passed\"]) for c in r[\"checks\"]])",
  "sys.exit(0 if key(a) == key(b) else 1)' \"$tmp/$set.json\" \"$f\"",
  "  then echo \"OK    $set\"; else echo \"DIFF  $set\"; fail=1; fi",
  "done",
  "rm -rf \"$tmp\"; exit $fail"), file.path(crate, "semantic", "verify.sh"))
writeLines(c(
  "# Semantic layer of this run (OWL + SHACL)", "",
  "The Z3 formalisation (`formal/`) checks the arithmetic and logic of the values. This folder checks the",
  "*meaning and structure* of the published metadata, in shared vocabularies (schema.org, PROV-O, SKOS).", "",
  "- `ontology/epi.ttl`: the epi ontology (OWL 2 RL): PECO classes, variables and tables, roles (SKOS), and the",
  "  alignment that reads RO-Crate actions as PROV-O activities (classified by instrument: stage run, validation,",
  "  Z3 verification, semantic check), with a transitive `epi:dependsOn` lineage.",
  "- `shapes/*.ttl`: the SHACL shapes (the guardrails).",
  "- `context/ro-crate-1.2-subset.jsonld`: the JSON-LD context used to read `ro-crate-metadata.json` offline.",
  "- `<set>.kg.nt`: the knowledge graph the checks ran on (sorted N-Triples); `<set>.report.ttl`: the SHACL",
  "  report; `<set>.json`: per check the focus nodes, violations and verdict.",
  "- Every set starts with `graph_consistent` (no OWL inconsistency), and a shape without focus nodes fails",
  "  (vacuity guard): the counterparts of Z3's `facts_consistent`.", "",
  "Re-check: `sh semantic/verify.sh`. The package step's own semantic results (this crate is described,",
  "checksummed and traceable) are recorded in the run folder as `semantic/package.*`, like `formal/package.*`."),
  file.path(crate, "semantic", "README.md"))
copied <- c(copied, "semantic/verify.sh", "semantic/README.md")
}

# ---- 2. README -------------------------------------------------------------------------------
res <- fromJSON(rd("05_report", "results.json"), simplifyVector = FALSE)
writeLines(c(
  sprintf("# %s", fair$title), "", fair$description, "",
  "## Research question", "", Q$text, "",
  sprintf("Key finding (verdict `%s`): %s", res$verdict, res$headline), "",
  "## Contents", "",
  "| Path | What |", "|---|---|",
  "| `ro-crate-metadata.json` | RO-Crate 1.2 metadata (JSON-LD): every file, the research question, provenance actions |",
  "| `00_protocol/` | formal research question (`question.json`, `protocol.md`) and data dictionary (`data_dictionary.csv`, `data_dictionary.json`) |",
  sprintf("| `input/` | the spec%s |", if (include_rows) " and the raw linelist snapshot" else " (the raw linelist is withheld: row level)"),
  sprintf("| `01_clean/` … `05_report/` | stage outputs and their validation results%s |", if (include_rows) "" else "; row-level files withheld"),
  if (ON[["z3"]]) "| `formal/` | Z3 theory, instances, outputs and results; `verify.sh` |",
  if (ON[["semantic"]]) "| `semantic/` | OWL ontology, SHACL shapes, knowledge graph and SHACL reports; `verify.sh` |",
  if (!all(ON)) sprintf("| (not run) | components disabled in this evaluation run: %s |", paste(TOGGLES[!ON], collapse = ", ")),
  "| `materials/` | the code, skills, contracts and dictionary schema that produced this run |",
  "| `manifest.json`, `log.jsonl`, `stages/`, `checkpoints/`, `approvals/`, `logs/` | provenance |", "",
  "## Verify", "",
  "Every file's `sha256` and `contentSize` are recorded in `ro-crate-metadata.json`.", "",
  if (ON[["z3"]]) c("To re-check the formal verification (needs `z3` on the PATH):", "", "    sh formal/verify.sh", ""),
  if (ON[["semantic"]]) c("To re-check the semantic layer (needs python3 with rdflib, pyshacl, owlrl, pyyaml):", "", "    sh semantic/verify.sh", ""),
  "## Licence and citation", "",
  sprintf("Content licence: %s. Creators: %s.", fair$license, paste(vapply(fair$creators, `[[`, "", "name"), collapse = "; ")),
  if (!is.null(fair$identifier)) sprintf("Identifier: %s", fair$identifier)), file.path(crate, "README.md"))
copied <- c(copied, "README.md")
copied <- unique(copied)

# ---- 3. metadata -------------------------------------------------------------------------------
mime <- function(p) switch(tolower(tools::file_ext(p)), csv = "text/csv", json = "application/json", md = "text/markdown",
  html = "text/html", png = "image/png", yaml = "application/yaml", yml = "application/yaml", smt2 = "text/plain",
  out = "text/plain", log = "text/plain", jsonl = "application/x-ndjson", r = "text/x-r-source", py = "text/x-python",
  sh = "application/x-sh", ttl = "text/turtle", nt = "application/n-triples", jsonld = "application/ld+json",
  "application/octet-stream")
describe <- function(p) {
  d <- c("input/spec.yaml" = "Analysis spec as used by the run (snapshot).",
         "input/raw.csv" = "Raw linelist as received (read-only snapshot).",
         "input/ledger.jsonl" = "Knowledge ledger as it stood when the run started (read-only snapshot): earlier hypothesis outcomes, hash-chained; the learning obligations were checked against it.",
         "manifest.json" = "Run manifest: input hashes, code digest, git commit, packages, solver.",
         "log.jsonl" = "Step log of the harness.",
         "00_protocol/question.json" = "Formal research question (PECO) with operational definitions.",
         "00_protocol/protocol.md" = "Protocol rendered from question.json.",
         "00_protocol/data_dictionary.csv" = "Data dictionary (one row per variable).",
         "00_protocol/data_dictionary.json" = "Data dictionary as Frictionless Table Schemas.",
         "05_report/report.md" = "Report (Markdown).", "05_report/report.html" = "Report (HTML).",
         "05_report/results.json" = "Structured results from which the report is rendered.",
         "formal/verify.sh" = "Re-runs Z3 on every formal instance and compares with the recorded output.",
         "semantic/verify.sh" = "Re-runs the OWL 2 RL + SHACL checks of every semantic set and compares with the recorded results.",
         "semantic/README.md" = "What the semantic layer (OWL ontology, SHACL shapes, knowledge graph) checks.",
         "semantic/ontology/epi.ttl" = "The epi ontology (OWL 2 RL), aligned to schema.org, PROV-O and SKOS.",
         "semantic/context/ro-crate-1.2-subset.jsonld" = "Local subset of the RO-Crate 1.2 JSON-LD context, for offline reading.")
  if (!is.na(d[p])) return(unname(d[p]))
  t <- dd[dd$file == p, ]
  if (startsWith(p, "formal/theory/")) return(sprintf("SMT-LIB 2.6 theory: %s.", basename(p)))
  if (grepl("^formal/.*\\.smt2$", p)) return(sprintf("Self-contained Z3 instance of formal set '%s'.", sub("\\.smt2$", "", basename(p))))
  if (grepl("^formal/.*\\.out$", p)) return(sprintf("Z3 output for formal set '%s'.", sub("\\.out$", "", basename(p))))
  if (grepl("^formal/.*\\.json$", p)) return(sprintf("Obligation results of formal set '%s'.", sub("\\.json$", "", basename(p))))
  if (grepl("validation\\.json$", p)) return(sprintf("Independent validator result of stage folder %s.", dirname(p)))
  if (startsWith(p, "semantic/shapes/")) return(sprintf("SHACL shapes: %s.", basename(p)))
  if (grepl("^semantic/.*\\.kg\\.nt$", p)) return(sprintf("Knowledge graph checked by semantic set '%s' (sorted N-Triples).", sub("\\.kg\\.nt$", "", basename(p))))
  if (grepl("^semantic/.*\\.report\\.ttl$", p)) return(sprintf("SHACL validation report of semantic set '%s'.", sub("\\.report\\.ttl$", "", basename(p))))
  if (grepl("^semantic/[^/]*\\.json$", p)) return(sprintf("Check results of semantic set '%s' (OWL consistency and SHACL shapes).", sub("\\.json$", "", basename(p))))
  if (startsWith(p, "materials/")) return(sprintf("Research material: %s.", sub("^materials/", "", p)))
  if (startsWith(p, "logs/")) return("Console log of a stage step.")
  if (startsWith(p, "stages/")) return("Record of a validated and verified stage (output and formal hashes).")
  if (startsWith(p, "checkpoints/")) return("Checkpoint record (hashes presented for review).")
  if (startsWith(p, "approvals/")) return("Human approval record (bound to hashes; name not authenticated).")
  sprintf("Output of the pipeline: %s.", p)
}
# references: a single value when there is one (RO-Crate 1.2 recommends no singleton arrays)
ref <- function(x) if (length(x) == 1) list(`@id` = unname(x)) else lapply(unname(x), function(i) list(`@id` = i))
withheld_id <- function(p) if (length(p)) paste0("#withheld/", p) else character()
entity_for_path <- function(p) if (p %in% withheld) withheld_id(p) else p
graph <- list()
add <- function(e) graph[[length(graph) + 1]] <<- e

var_id <- function(f, v) sprintf("#var/%s/%s", f, v)
for (p in sort(copied)) {
  full <- file.path(crate, p)
  e <- list(`@id` = p, `@type` = if (grepl("\\.(R|py|sh)$", p)) list("File", "SoftwareSourceCode") else "File",
            name = basename(p), description = describe(p), encodingFormat = mime(p),
            contentSize = as.character(file.size(full)), sha256 = sha256(full))
  if (grepl("\\.(R)$", p)) e$programmingLanguage <- list(`@id` = "#R")
  if (grepl("\\.smt2$", p)) e$conformsTo <- list(`@id` = "#smt-lib-2.6")
  if (startsWith(p, "semantic/shapes/")) e$conformsTo <- list(`@id` = "https://www.w3.org/TR/shacl/")
  if (p == "semantic/ontology/epi.ttl") e$conformsTo <- list(`@id` = "https://www.w3.org/TR/owl2-profiles/#OWL_2_RL")
  if (p == "00_protocol/data_dictionary.json") e$conformsTo <- list(`@id` = "https://specs.frictionlessdata.io/table-schema/")
  if (p %in% c("00_protocol/data_dictionary.csv", "00_protocol/data_dictionary.json"))
    e$about <- ref(sort(unique(c(intersect(dd$file, copied), withheld_id(intersect(dd$file, withheld))))))
  if (p == "00_protocol/question.json") e$about <- list(`@id` = "#research-question")
  if (grepl("\\.csv$", p)) {
    cols <- names(read.csv(full, nrows = 1, check.names = FALSE, colClasses = "character"))
    e$variableMeasured <- ref(var_id(p, cols))
  }
  add(e)
}
# variables (from the data dictionary) for every included table
for (i in seq_len(nrow(dd))) {
  if (!dd$file[i] %in% copied) next
  add(c(list(`@id` = var_id(dd$file[i], dd$variable[i]), `@type` = "PropertyValue", name = dd$variable[i],
             description = sprintf("%s. %s Type: %s%s. Missing: %s. PECO role: %s.", dd$title[i], dd$description[i], dd$type[i],
                                   if (nzchar(dd$domain[i])) paste0("; domain ", dd$domain[i]) else "", dd$missing[i], dd$peco_role[i])),
        if (nzchar(dd$unit[i])) list(unitText = dd$unit[i])))
}
# withheld row-level files: described, not shipped
for (p in withheld) add(list(`@id` = paste0("#withheld/", p), `@type` = "CreativeWork", name = p,
  description = "Row-level file (case identifiers or raw values) withheld from this crate by the spec (fair.row_level_data: reference_only).",
  encodingFormat = mime(p), contentSize = as.character(file.size(rd(p))), sha256 = sha256(rd(p)),
  conditionsOfAccess = "Contains case-level surveillance data; available from the data controller on request, under the applicable data protection rules."))

# people, licence, question, software
creators <- lapply(seq_along(fair$creators), function(i) { c0 <- fair$creators[[i]]
  c(list(`@id` = c0$orcid %||% sprintf("#creator-%d", i), `@type` = "Person", name = c0$name),
    if (!is.null(c0$affiliation)) list(affiliation = c0$affiliation)) })
for (c0 in creators) add(c0)
add(list(`@id` = fair$license, `@type` = "CreativeWork", name = sub("^.*/", "", fair$license)))
peco <- list(
  list(`@id` = "#peco/population", `@type` = "PropertyValue", name = "Population", description = Q$population$description,
       value = sprintf("districts: %s; sex: %s; age: %s",
                       if (isTRUE(Q$population$operational$districts_all)) "all" else paste(unlist(Q$population$operational$districts), collapse = ", "),
                       if (isTRUE(Q$population$operational$sex_all)) "all" else paste(unlist(Q$population$operational$sex), collapse = ", "),
                       if (isTRUE(Q$population$operational$age_all)) "all" else paste(unlist(Q$population$operational$age_range), collapse = " to "))),
  list(`@id` = "#peco/exposure", `@type` = "PropertyValue", name = "Exposure", description = Q$exposure$description, value = Q$exposure$operational$definition),
  list(`@id` = "#peco/comparator", `@type` = "PropertyValue", name = "Comparator", description = Q$comparator$description, value = Q$comparator$operational$definition),
  list(`@id` = "#peco/outcome", `@type` = "PropertyValue", name = "Outcome", description = Q$outcome$description, value = Q$outcome$operational$definition),
  list(`@id` = "#peco/effect-measure", `@type` = "PropertyValue", name = "Effect measure", description = Q$effect_measure$definition, value = Q$effect_measure$id),
  list(`@id` = "#peco/time-frame", `@type` = "PropertyValue", name = "Time frame",
       description = sprintf("%s to %s", Q$time_frame$start_rule, Q$time_frame$end_rule),
       value = sprintf("%s to %s", Q$time_frame$start %||% "first onset", Q$time_frame$end)))
for (p in peco) add(p)
add(list(`@id` = "#research-question", `@type` = "CreativeWork", name = "Research question (PECO)", text = Q$text,
         description = sprintf("Question type %s, fixed before data processing (00_protocol).", Q$type),
         hasPart = ref(vapply(peco, `[[`, "", "@id")), subjectOf = ref(c("00_protocol/question.json", "00_protocol/protocol.md"))))
add(list(`@id` = "#R", `@type` = "ComputerLanguage", name = "R", version = manifest$r_version, url = "https://www.r-project.org/"))
add(list(`@id` = "#smt-lib-2.6", `@type` = "CreativeWork", name = "SMT-LIB Standard, version 2.6", url = "https://smt-lib.org/"))
add(list(`@id` = "#z3", `@type` = "SoftwareApplication", name = "Z3 theorem prover", softwareVersion = manifest$solver %||% "",
         url = "https://github.com/Z3Prover/z3"))
sem_engine <- if (ON[["semantic"]] && length(SEMANTIC_SETS)) fromJSON(rd("semantic", paste0(SEMANTIC_SETS[1], ".json")), simplifyVector = FALSE)$engine else list()
add(list(`@id` = "#pyshacl", `@type` = "SoftwareApplication", name = "pySHACL with OWL 2 RL closure (owlrl, rdflib)",
         softwareVersion = sprintf("pyshacl %s; owlrl %s; rdflib %s", sem_engine$pyshacl %||% "?", sem_engine$owlrl %||% "?", sem_engine$rdflib %||% "?"),
         url = "https://github.com/RDFLib/pySHACL", hasPart = ref(intersect(c("materials/framework/semantic/check.py", "materials/framework/semantic/kg.py"), copied))))
add(list(`@id` = "https://www.w3.org/TR/shacl/", `@type` = "CreativeWork", name = "Shapes Constraint Language (SHACL)"))
add(list(`@id` = "https://www.w3.org/TR/owl2-profiles/#OWL_2_RL", `@type` = "CreativeWork", name = "OWL 2 RL profile"))
add(list(`@id` = "#harness", `@type` = "SoftwareApplication", name = "epi-pipeline harness (run_pipeline.R)",
         softwareVersion = manifest$code_digest, hasPart = ref("materials/run_pipeline.R")))
skill_desc <- function(dir) { md <- readLines(file.path(root, dir, "SKILL.md")); sub("^description:\\s*", "", grep("^description:", md, value = TRUE)[1]) }
for (st in contracts$stages) {
  sk <- basename(st$skill)
  add(list(`@id` = paste0("#skill/", sk), `@type` = "SoftwareApplication", name = sk, description = skill_desc(st$skill),
           softwareVersion = manifest$code_digest,
           hasPart = ref(intersect(file.path("materials", st$skill, c("SKILL.md", "scripts/run.R", "scripts/validate.R")), copied))))
}

# provenance: one CreateAction per stage, per validator and per formal set; ReviewAction per approval
ev <- lapply(readLines(rd("log.jsonl")), fromJSON)
t_of <- function(kind, stage) { e <- Filter(function(x) identical(x$event, kind) && identical(x$stage, stage), ev); if (length(e)) e[[length(e)]] else NULL }
iso <- function(t, minus = 0) format(as.POSIXct(t, format = "%Y-%m-%dT%H:%M:%S") - minus, "%Y-%m-%dT%H:%M:%S%z")
stage_outputs <- function(s) { st <- contracts$stages[[match(s, stages)]]
  vapply(file.path(st$dir, names(st$outputs)), entity_for_path, "") }
stage_inputs <- function(s) { st <- contracts$stages[[match(s, stages)]]; r <- unlist(st$reads)
  if (identical(r, "*")) r <- unlist(lapply(prior[seq_len(match(s, prior) - 1)], function(x) names(stage_outputs(x))))
  unname(vapply(r, entity_for_path, "")) }
actions <- character()
for (s in prior) {
  run <- t_of("stage_run", s); val <- t_of("stage_validate", s); frm <- t_of("stage_formal", s)
  if (is.null(run)) next
  st <- contracts$stages[[match(s, stages)]]
  add(list(`@id` = paste0("#action/", s), `@type` = "CreateAction", name = sprintf("Run stage '%s'", s),
           instrument = list(`@id` = paste0("#skill/", basename(st$skill))), object = ref(stage_inputs(s)),
           result = ref(unname(stage_outputs(s))), startTime = iso(run$time, run$seconds), endTime = iso(run$time),
           actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
  actions <- c(actions, paste0("#action/", s))
  if (!is.null(val)) {
  add(list(`@id` = paste0("#action/", s, "/validate"), `@type` = "CreateAction", name = sprintf("Validate stage '%s'", s),
           instrument = list(`@id` = file.path("materials", st$skill, "scripts/validate.R")), object = ref(unname(stage_outputs(s))),
           result = ref(file.path(st$dir, "validation.json")), endTime = iso(val$time),
           actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
  actions <- c(actions, paste0("#action/", s, "/validate"))
  }
  if (!is.null(frm)) {
  add(list(`@id` = paste0("#action/", s, "/formal"), `@type` = "CreateAction", name = sprintf("Z3 proof obligations of stage '%s'", s),
           instrument = list(`@id` = "#z3"), object = ref(c(unname(stage_outputs(s)), paste0("formal/theory/", s, ".smt2"))),
           result = ref(paste0("formal/", s, c(".smt2", ".out", ".json"))), startTime = iso(frm$time, frm$seconds), endTime = iso(frm$time),
           actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
  actions <- c(actions, paste0("#action/", s, "/formal"))
  }
  sem <- t_of("stage_semantic", s)
  if (s %in% SEMANTIC_SETS && !is.null(sem)) {
    add(list(`@id` = paste0("#action/", s, "/semantic"), `@type` = "CreateAction", name = sprintf("OWL/SHACL checks of stage '%s'", s),
             instrument = list(`@id` = "#pyshacl"),
             object = ref(c(unname(stage_outputs(s)), "semantic/ontology/epi.ttl", paste0("semantic/shapes/", s, ".ttl"))),
             result = ref(paste0("semantic/", s, SEMANTIC_FILES)), startTime = iso(sem$time, sem$seconds), endTime = iso(sem$time),
             actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
    actions <- c(actions, paste0("#action/", s, "/semantic"))
  }
}
if (ON[["z3"]]) {
add(list(`@id` = "#action/spec/formal", `@type` = "CreateAction", name = "Z3 preflight obligations of the spec",
         instrument = list(`@id` = "#z3"), object = ref(c("input/spec.yaml", "formal/theory/spec.smt2")),
         result = ref(paste0("formal/spec", c(".smt2", ".out", ".json"))), endTime = manifest$created,
         actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
actions <- c(actions, "#action/spec/formal")
add(list(`@id` = "#action/learning/formal", `@type` = "CreateAction", name = "Z3 obligations of the hypothesis against the knowledge ledger",
         instrument = list(`@id` = "#z3"), object = ref(c("input/spec.yaml", "input/ledger.jsonl", "formal/theory/learning.smt2")),
         result = ref(paste0("formal/learning", c(".smt2", ".out", ".json"))), endTime = manifest$created,
         actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
actions <- c(actions, "#action/learning/formal")
}
# the configuration this run used: which guard components ran (architecture.yaml)
for (t in TOGGLES) add(list(`@id` = paste0("#component/", t), `@type` = "PropertyValue", name = t,
                            propertyID = "https://github.com/albertjanvanhoek/hackathon/blob/main/epi-pipeline/architecture.yaml",
                            value = if (ON[[t]]) "enabled" else "disabled"))
add(list(`@id` = "#configuration", `@type` = "CreativeWork", name = "Pipeline configuration",
         description = if (all(ON)) "Every guard component ran." else
           sprintf("Evaluation run with components disabled: %s. Checks of disabled components did not run.", paste(TOGGLES[!ON], collapse = ", ")),
         hasPart = ref(paste0("#component/", TOGGLES))))
for (f in list.files(rd("approvals"), "\\.json$", full.names = TRUE)) {
  a <- fromJSON(f, simplifyVector = FALSE); pid <- paste0("#approver/", gsub("[^A-Za-z0-9]+", "-", tolower(a$approver)))
  if (!pid %in% vapply(graph, `[[`, "", "@id")) add(list(`@id` = pid, `@type` = "Person", name = a$approver))
  add(list(`@id` = paste0("#approval/", a$stage), `@type` = "ReviewAction", name = sprintf("Human approval of stage '%s'", a$stage),
           agent = list(`@id` = pid), object = ref(unname(stage_outputs(a$stage))), endTime = a$time,
           description = sprintf("%s. Note: %s", a$method, a$note %||% ""), result = ref(file.path("approvals", basename(f))),
           actionStatus = list(`@id` = "http://schema.org/CompletedActionStatus")))
  actions <- c(actions, paste0("#approval/", a$stage))
}

root_entity <- c(list(
  `@id` = "./", `@type` = "Dataset", name = fair$title, description = fair$description,
  datePublished = substr(manifest$created, 1, 10), license = list(`@id` = fair$license),
  creator = ref(vapply(creators, `[[`, "", "@id")), keywords = paste(unlist(fair$keywords), collapse = ", "),
  conformsTo = list(`@id` = "https://w3id.org/ro/wfrun/process/0.5"),
  about = list(`@id` = "#research-question"),
  hasPart = ref(sort(copied)),
  mentions = ref(c(actions, withheld_id(withheld), "#configuration"))),
  if (!is.null(fair$identifier)) list(identifier = fair$identifier))
descriptor <- list(`@id` = "ro-crate-metadata.json", `@type` = "CreativeWork",
                   conformsTo = list(`@id` = "https://w3id.org/ro/crate/1.2"), about = list(`@id` = "./"))
profile <- list(`@id` = "https://w3id.org/ro/wfrun/process/0.5", `@type` = "CreativeWork",
                name = "Process Run Crate", version = "0.5")
meta <- list(`@context` = "https://w3id.org/ro/crate/1.2/context",
             `@graph` = c(list(descriptor, root_entity, profile), graph))
write_json(meta, file.path(crate, "ro-crate-metadata.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)

# ---- 4. preview ----------------------------------------------------------------------------------
esc <- function(x) { x <- gsub("&", "&amp;", x, fixed = TRUE); x <- gsub("<", "&lt;", x, fixed = TRUE); gsub(">", "&gt;", x, fixed = TRUE) }
by_id <- setNames(graph, vapply(graph, `[[`, "", "@id"))
rows <- vapply(sort(copied), function(p) sprintf("<tr><td><a href=\"%s\">%s</a></td><td>%s</td><td>%s</td><td><code>%s</code></td></tr>",
  esc(p), esc(p), esc(by_id[[p]]$description), by_id[[p]]$contentSize, substr(by_id[[p]]$sha256, 1, 12)), "")
html <- c("<!DOCTYPE html>", "<html lang=\"en\"><head><meta charset=\"utf-8\">", sprintf("<title>%s</title>", esc(fair$title)),
  "<style>body{font-family:system-ui,sans-serif;max-width:1100px;margin:2rem auto;padding:0 1rem;line-height:1.45}",
  "table{border-collapse:collapse;width:100%;font-size:.9rem}td,th{border-bottom:1px solid #ddd;padding:.3rem .5rem;text-align:left;vertical-align:top}",
  "code{font-size:.85rem}</style>",
  sprintf("<script type=\"application/ld+json\">%s</script>", toJSON(meta, auto_unbox = TRUE, digits = NA)),
  "</head><body>",
  sprintf("<h1>%s</h1><p>%s</p>", esc(fair$title), esc(fair$description)),
  sprintf("<p><strong>Licence:</strong> <a href=\"%s\">%s</a> &middot; <strong>Creators:</strong> %s &middot; <strong>Published:</strong> %s</p>",
          esc(fair$license), esc(fair$license), esc(paste(vapply(fair$creators, `[[`, "", "name"), collapse = "; ")), substr(manifest$created, 1, 10)),
  "<h2>Research question (PECO)</h2>", sprintf("<p>%s</p>", esc(Q$text)),
  "<table><tr><th>element</th><th>description</th><th>operational</th></tr>",
  vapply(peco, function(p) sprintf("<tr><td>%s</td><td>%s</td><td>%s</td></tr>", esc(p$name), esc(p$description), esc(p$value)), ""),
  "</table>",
  sprintf("<h2>Key finding</h2><p>%s <em>(verdict <code>%s</code>)</em></p>", esc(res$headline), esc(res$verdict)),
  sprintf("<p>Report: <a href=\"05_report/report.md\">05_report/report.md</a>. Formal verification: <a href=\"formal/README.md\">formal/</a>.%s</p>",
          if (length(withheld)) sprintf(" Withheld row-level files: %s.", esc(paste(withheld, collapse = ", "))) else ""),
  sprintf("<h2>Files (%d)</h2>", length(copied)),
  "<table><tr><th>path</th><th>description</th><th>bytes</th><th>sha256</th></tr>", rows, "</table>",
  "<p>Metadata: <a href=\"ro-crate-metadata.json\">ro-crate-metadata.json</a> (RO-Crate 1.2).</p>", "</body></html>")
writeLines(html, file.path(crate, "ro-crate-preview.html"))

write_json(list(crate = "06_package/crate", rocrate = "1.2", profile = "https://w3id.org/ro/wfrun/process/0.5",
                n_files = length(copied), bytes = sum(file.size(file.path(crate, copied))),
                row_level_data = fair$row_level_data, withheld = withheld, n_entities = length(meta[["@graph"]]),
                n_actions = length(actions)),
           file.path(out, "package_report.json"), auto_unbox = TRUE, pretty = TRUE)
cat(sprintf("package: RO-Crate with %d files, %d entities, %d withheld\n", length(copied), length(meta[["@graph"]]), length(withheld)))
