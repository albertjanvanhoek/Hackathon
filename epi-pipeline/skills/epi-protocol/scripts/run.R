#!/usr/bin/env Rscript
# epi-protocol: spec -> 00_protocol/{question.json, protocol.md, data_dictionary.csv, data_dictionary.json}
# Reads ONLY the spec (and the framework's dictionary.yaml / contracts.yaml): the formal research
# question and the data dictionary are fixed before any data is processed.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
root <- Sys.getenv("EPI_ROOT", ".")
out <- file.path(run_dir, "00_protocol"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
dict <- read_yaml(file.path(root, "dictionary.yaml"))
q <- spec$question; ref <- spec$reference; m <- spec$model
if (!identical(q$type, "growth_trend")) stop("question.type '", q$type, "' is not implemented")
`%||%` <- function(a, b) if (is.null(a)) b else a
get_path <- function(x, path) { for (k in strsplit(path, ".", fixed = TRUE)[[1]]) x <- x[[k]]; x }
is_all <- function(x) identical(x, "all") || identical(unlist(x), "all")

# ---- operational definitions -------------------------------------------------------------
district_domain <- c(unlist(ref$districts), "unknown")
sex_domain <- names(ref$sex_codes)
pop <- q$population
age_all <- is_all(pop$age_years)
cutoff <- as.Date(spec$data$cutoff_date)
auto <- identical(m$fit_window, "auto")
tf_end <- if (auto) cutoff - m$right_truncation_days else as.Date(unlist(m$fit_window))[2]

variables <- list(
  list(role = "population", file = "01_clean/clean.csv", variable = "case_id"),
  list(role = "population", file = "01_clean/clean.csv", variable = "district"),
  list(role = "population", file = "01_clean/clean.csv", variable = "sex"),
  list(role = "population", file = "01_clean/clean.csv", variable = "age_years"),
  list(role = "population", file = "01_clean/clean.csv", variable = "date_report"),
  list(role = "outcome_timing", file = "01_clean/clean.csv", variable = "date_onset"),
  list(role = "exposure", file = "02_analyse/incidence_daily.csv", variable = "date"),
  list(role = "comparator", file = "02_analyse/incidence_daily.csv", variable = "date"),
  list(role = "outcome", file = "02_analyse/incidence_daily.csv", variable = "cases"),
  list(role = "time_frame", file = "03_model/model_fit.csv", variable = "in_window"),
  list(role = "effect_measure", file = "03_model/estimates.csv", variable = "estimate"),
  list(role = "missing_outcome_timing", file = "02_analyse/completeness_weekly.csv", variable = "prop_with_onset"))

question <- list(
  type = q$type, title = spec$analysis$question, disease = spec$analysis$disease, text = q$text,
  population = list(
    description = pop$description,
    operational = list(
      unit = "unique recorded case: deduplicated normalised case id in the linelist, notified by the data cutoff",
      districts_all = is_all(pop$districts), districts = if (is_all(pop$districts)) district_domain else unlist(pop$districts),
      sex_all = is_all(pop$sex), sex = if (is_all(pop$sex)) sex_domain else unlist(pop$sex),
      age_all = age_all, age_range = if (age_all) NULL else as.numeric(unlist(pop$age_years)),
      unknown_age_rule = if (age_all) "cases with unknown age are included" else "cases with unknown age are excluded",
      notified_by = format(cutoff)),
    formal = "in_population(district, sex, age_known, age) in framework/formal/theory/peco.smt2, parameters from the spec"),
  exposure = list(description = q$exposure$description,
                  operational = list(definition = "symptom onset on day t+1, t+1 within the time frame", onset_day_offset = 1L,
                                     variable = "02_analyse/incidence_daily.csv:date")),
  comparator = list(description = q$comparator$description,
                    operational = list(definition = "symptom onset on day t, t within the time frame", onset_day_offset = 0L,
                                       variable = "02_analyse/incidence_daily.csv:date")),
  outcome = list(description = q$outcome$description,
                 operational = list(definition = "number of population cases whose onset date is known and within [plausible_onset_min, cutoff], per onset day",
                                    variable = "02_analyse/incidence_daily.csv:cases",
                                    plausible_onset_min = ref$plausible_onset_min)),
  time_frame = list(auto = auto, start = if (auto) NULL else unlist(m$fit_window)[1],
                    start_rule = if (auto) "first onset date in the population" else "fixed in the spec",
                    end = format(tf_end), cutoff = format(cutoff), right_truncation_days = m$right_truncation_days,
                    end_rule = if (auto) "cutoff minus right-truncation days (reporting delay)" else "fixed in the spec"),
  effect_measure = list(id = q$effect_measure,
                        definition = "r such that E[cases(t+1)] / E[cases(t)] = exp(r) within the time frame (log incidence rate ratio per day)",
                        model = "log-linear quasi-Poisson regression of daily counts on onset day (glm, log link)",
                        confidence_level = q$confidence_level, interval = "Wald",
                        derived = list(
                          list(name = "doubling_time / halving_time", definition = "log(2) / |r|, days"),
                          list(name = "R", definition = sprintf("(1 + r*theta)^k, gamma generation interval mean %s sd %s days (Wallinga-Lipsitch)",
                                                                m$generation_interval$mean, m$generation_interval$sd)))),
  missing_outcome_timing = list(
    event = "case in the population without a known, plausible onset date",
    handling = "excluded from the outcome counts; monitored by the share with onset date per report week",
    consequence = sprintf("if that share changes by >= %s (p < 0.05) over the time frame the verdict is uncertain_observation",
                          m$completeness_drift_threshold)),
  decision_rule = list(
    list(verdict = "uncertain_observation", condition = "onset-date completeness drift detected",
         licensed_claim = "the trend in recorded onset-dated cases may reflect reporting"),
    list(verdict = "growing", condition = "no drift and lower bound of r > 0",
         licensed_claim = "recorded cases with a known onset date are increasing"),
    list(verdict = "declining", condition = "no drift and upper bound of r < 0",
         licensed_claim = "recorded cases with a known onset date are decreasing"),
    list(verdict = "uncertain", condition = "no drift and the interval of r includes 0",
         licensed_claim = "the trend in recorded cases with a known onset date is uncertain")),
  decision_rule_formal = "verdict_of and licensed_* in framework/formal/theory/core.smt2",
  not_licensed = "claims about the outbreak itself (growth or decline of infections) need stable case ascertainment, which these data cannot test",
  assumptions = list(
    list(text = "constant exponential growth within the time frame", testable = TRUE, checked_by = "first vs second half warning (03_model)"),
    list(text = "stable share of cases with a known onset date", testable = TRUE, checked_by = "completeness_trend (03_model)"),
    list(text = "stable case ascertainment", testable = FALSE, checked_by = "not testable with linelist data"),
    list(text = "generation interval as in the spec", testable = FALSE, checked_by = "literature source stated in the spec")),
  variables = variables)
# ---- hypothesis (optional): stated before the data, assessed by a fixed rule in 05_report -------------
h <- spec$hypothesis
question$hypothesis <- if (is.null(h)) list(present = FALSE) else {
  k <- intersect(names(h$region), c("at_least", "at_most", "between", "outside"))
  v <- as.numeric(unlist(h$region[[k]])); if (length(v) == 1) v <- c(v, v)
  inside <- switch(k, at_least = 1 - v[1], at_most = v[1] + 1, between = v[2] - v[1], outside = 2 - (v[2] - v[1]))
  list(present = TRUE, id = h$id, version = as.integer(h$version), statement = h$statement, rationale = h$rationale,
       parameter = h$parameter, estimand = q$effect_measure,
       region = list(kind = k, a = v[1], b = v[2]),
       region_text = switch(k, at_least = sprintf("r >= %s per day", format(v[1])), at_most = sprintf("r <= %s per day", format(v[1])),
                            between = sprintf("%s <= r <= %s per day", format(v[1]), format(v[2])),
                            outside = sprintf("r < %s or r > %s per day", format(v[1]), format(v[2]))),
       content = round(1 - inside / 2, 4),
       content_definition = "share of the plausible range of r ([-1, 1] per day) that would contradict the hypothesis",
       revises = h$revises, accounts_for = as.list(unlist(h$accounts_for)),
       assessment = list(
         list(outcome = "not_assessable", condition = "onset-date completeness drift detected"),
         list(outcome = "supported", condition = "no drift and the whole 95% interval of r lies inside the region"),
         list(outcome = "contradicted", condition = "no drift and the whole 95% interval of r lies outside the region"),
         list(outcome = "inconclusive", condition = "no drift and the interval lies partly inside and partly outside the region")),
       formal = "hyp_outcome_of in framework/formal/theory/core.smt2; revisions checked against the knowledge ledger by framework/formal/theory/learning.smt2")
}
write_json(question, file.path(out, "question.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")

# ---- data dictionary ---------------------------------------------------------------------------
resolve <- function(v) if (is.character(v) && length(v) == 1 && startsWith(v, "spec:")) get_path(spec, sub("^spec:", "", v)) else v
std_vars <- dict$tables[["01_clean/clean.csv"]]$variables
raw_vars <- setNames(lapply(names(spec$data$columns), function(std) list(
  title = paste("Raw", std_vars[[std]]$title %||% std), type = "string", role = std_vars[[std]]$role %||% "provenance",
  description = sprintf("Value as received for '%s'; cleaned into 01_clean/clean.csv:%s.", std, std),
  missing = "empty string")), unname(unlist(spec$data$columns)))
tables <- c(setNames(list(list(description = "Raw linelist as received (read-only snapshot; row level).", variables = raw_vars)),
                     dict$raw_table), dict$tables)

rows <- list(); resources <- list()
for (f in names(tables)) {
  fields <- list()
  for (vn in names(tables[[f]]$variables)) {
    v <- tables[[f]]$variables[[vn]]
    enum <- if (identical(v$type, "categorical"))
      c(unlist(v[["values"]]), if (!is.null(v[["values_from"]])) unlist(get_path(spec, v[["values_from"]])),
        if (!is.null(v[["values_from_keys"]])) names(get_path(spec, v[["values_from_keys"]])), unlist(v[["extra_values"]])) else NULL
    lo <- resolve(v$min); hi <- resolve(v$max)
    domain <- if (length(enum)) paste(enum, collapse = " | ") else if (!is.null(lo) || !is.null(hi))
      sprintf("[%s, %s]", lo %||% "-Inf", hi %||% "Inf") else ""
    rows[[length(rows) + 1]] <- data.frame(file = f, variable = vn, title = v$title %||% vn, description = v$description %||% "",
                                           type = v$type, unit = v$unit %||% "", format = v$format %||% "", domain = domain,
                                           missing = v$missing %||% "", peco_role = v$role %||% "")
    ts_type <- switch(v$type, categorical = "string", v$type)
    constraints <- list()
    if (length(enum)) constraints$enum <- enum
    if (!is.null(lo)) constraints[[if (v$type == "date") "minimum" else "minimum"]] <- lo
    if (!is.null(hi)) constraints$maximum <- hi
    fields[[length(fields) + 1]] <- c(list(name = vn, title = v$title %||% vn, description = v$description %||% "", type = ts_type),
      if (v$type == "date") list(format = "default"),
      if (length(constraints)) list(constraints = constraints),
      list(`x-unit` = v$unit %||% "", `x-peco-role` = v$role %||% "", `x-missing` = v$missing %||% "",
           `x-categorical` = identical(v$type, "categorical")))
  }
  resources[[length(resources) + 1]] <- list(path = f, description = tables[[f]]$description %||% "",
                                             format = "csv", schema = list(fields = fields, missingValues = list("")))
}
dd <- do.call(rbind, rows)
write.csv(dd, file.path(out, "data_dictionary.csv"), row.names = FALSE)
write_json(list(name = paste0(spec$analysis$id, "-data-dictionary"),
                description = "Data dictionary of the run: one Frictionless Table Schema per table (paths relative to the run folder and the RO-Crate).",
                conformsTo = "https://specs.frictionlessdata.io/table-schema/", resources = resources),
           file.path(out, "data_dictionary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)

# ---- protocol.md (rendered from question.json only) -----------------------------------------------
Q <- fromJSON(file.path(out, "question.json"), simplifyVector = FALSE)
op <- Q$population$operational
md_row <- function(...) paste("|", paste(..., sep = " | "), "|")
lines <- c(
  sprintf("# Protocol: %s", Q$title), "",
  sprintf("*%s; question type `%s`; fixed before data processing, approved at the `protocol` checkpoint.*", Q$disease, Q$type), "",
  "## Research question", "", Q$text, "",
  "## PECO", "",
  md_row("element", "description", "operational definition"), md_row("---", "---", "---"),
  md_row("Population", Q$population$description,
         sprintf("%s; districts: %s; sex: %s; age: %s (%s)", op$unit,
                 if (isTRUE(op$districts_all)) "all" else paste(unlist(op$districts), collapse = ", "),
                 if (isTRUE(op$sex_all)) "all" else paste(unlist(op$sex), collapse = ", "),
                 if (isTRUE(op$age_all)) "all" else paste(unlist(op$age_range), collapse = " to "), op$unknown_age_rule)),
  md_row("Exposure", Q$exposure$description, Q$exposure$operational$definition),
  md_row("Comparator", Q$comparator$description, Q$comparator$operational$definition),
  md_row("Outcome", Q$outcome$description, Q$outcome$operational$definition), "",
  sprintf("**Time frame:** %s to %s (%s; %s). Data cutoff %s, last %s days excluded for reporting delay.",
          Q$time_frame$start %||% "first onset", Q$time_frame$end, Q$time_frame$start_rule, Q$time_frame$end_rule,
          Q$time_frame$cutoff, Q$time_frame$right_truncation_days), "",
  sprintf("**Effect measure:** `%s` — %s. Model: %s; %s%% %s interval.", Q$effect_measure$id, Q$effect_measure$definition,
          Q$effect_measure$model, 100 * Q$effect_measure$confidence_level, Q$effect_measure$interval),
  paste0("Derived: ", paste(vapply(Q$effect_measure$derived, function(d) sprintf("%s = %s", d$name, d$definition), ""), collapse = "; "), "."), "",
  sprintf("**Missing outcome timing:** %s — %s; %s.", Q$missing_outcome_timing$event, Q$missing_outcome_timing$handling,
          Q$missing_outcome_timing$consequence), "",
  "## Decision rule (fixed)", "",
  md_row("verdict", "condition", "licensed claim"), md_row("---", "---", "---"),
  vapply(Q$decision_rule, function(d) md_row(paste0("`", d$verdict, "`"), d$condition, d$licensed_claim), ""), "",
  sprintf("Not licensed by these data: %s.", Q$not_licensed), "",
  "## Hypothesis (stated before the data)", "",
  if (isTRUE(Q$hypothesis$present)) c(
    sprintf("**%s, version %d:** %s", Q$hypothesis$id, Q$hypothesis$version, Q$hypothesis$statement), "",
    sprintf("- Region: %s (parameter `%s`, the effect measure).", Q$hypothesis$region_text, Q$hypothesis$parameter),
    sprintf("- Rationale: %s", Q$hypothesis$rationale),
    sprintf("- Empirical content: %.0f%% of the plausible range of r would contradict it.", 100 * Q$hypothesis$content),
    if (!is.null(Q$hypothesis$revises)) sprintf("- Revises %s, accounting for runs: %s.", Q$hypothesis$revises,
                                                paste(unlist(Q$hypothesis$accounts_for), collapse = ", ")),
    "- Assessment (fixed): supported if the whole 95% interval of r lies inside the region, contradicted if it lies wholly outside, inconclusive otherwise; not assessable if onset-date completeness drifts.", "") else
    c("None: this analysis is descriptive. (A hypothesis can be added to the spec under `hypothesis:`.)", ""),
  "## Assumptions", "",
  vapply(Q$assumptions, function(a) sprintf("- %s (%s)", a$text, a$checked_by), ""), "",
  "## Formalisation", "",
  sprintf("- Population predicate: %s.", Q$population$formal),
  sprintf("- Decision rule and claim licensing: %s.", Q$decision_rule_formal),
  "- Z3 obligations for this protocol: `formal/protocol.smt2` (theorems on the decision rule, claim licensing,",
  "  durations and R; instance checks of this question and the data dictionary). Results: `formal/protocol.json`.", "",
  "## Data dictionary", "",
  sprintf("%d variables in %d tables: `00_protocol/data_dictionary.csv` (human readable) and `00_protocol/data_dictionary.json` (Frictionless Table Schema).",
          nrow(dd), length(unique(dd$file))))
writeLines(lines, file.path(out, "protocol.md"))
cat(sprintf("protocol: PECO fixed, %d dictionary entries\n", nrow(dd)))
