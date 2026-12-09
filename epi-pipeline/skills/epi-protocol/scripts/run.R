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

# ---- outcome handling (v0.9): how the outcome date is chosen and what is done about missing
# onset dates and reporting delay. Fixed here, before the data, like the rest of the question.
oc <- q$outcome
oh <- list(date_basis = oc$date_basis %||% "onset", missing_onset = oc$missing_onset %||% "exclude",
           recent_days = oc$recent_days %||% "trim")
adj_default <- list(imputations = 20L, max_delay_days = 28L, donor_window_days = 7L, min_donors = 10L, seed = 1L, delay_drift_days = 2)
adj <- adj_default; for (k in names(m$adjustment)) adj[[k]] <- m$adjustment[[k]]
by_report <- oh$date_basis == "report"; impute <- oh$missing_onset == "impute"; nowcast <- oh$recent_days == "nowcast"
n_series <- if (impute || nowcast) as.integer(adj$imputations) else 1L
# the subject of every licensed claim: what exactly is counted
subject <- if (by_report) "recorded cases by report date" else {
  extras <- c(if (impute) "missing onset dates imputed", if (nowcast) "recent days corrected for reporting delay")
  if (impute) sprintf("recorded cases by onset date (%s)", paste(extras, collapse = ", ")) else
    paste0("recorded cases with a known onset date", if (length(extras)) sprintf(" (%s)", extras) else "")
}
drift_completeness <- !by_report && !impute
drift_delay <- by_report || impute || nowcast
drift_text <- paste(c(if (drift_completeness) sprintf("the share of cases with a known onset date changes by >= %s (p < 0.05) over the time frame", m$completeness_drift_threshold),
                      if (drift_delay) sprintf("the mean delay from onset to report changes by >= %s days (p < 0.05) over the time frame", adj$delay_drift_days)),
                    collapse = ", or ")

variables <- list(
  list(role = "population", file = "01_clean/clean.csv", variable = "case_id"),
  list(role = "population", file = "01_clean/clean.csv", variable = "district"),
  list(role = "population", file = "01_clean/clean.csv", variable = "sex"),
  list(role = "population", file = "01_clean/clean.csv", variable = "age_years"),
  list(role = "population", file = "01_clean/clean.csv", variable = "date_report"),
  list(role = "outcome_timing", file = "01_clean/clean.csv", variable = if (by_report) "date_report" else "date_onset"),
  list(role = "exposure", file = "02_analyse/incidence_daily.csv", variable = "date"),
  list(role = "comparator", file = "02_analyse/incidence_daily.csv", variable = "date"),
  list(role = "outcome", file = if (impute || nowcast) "03_model/imputations.csv" else "02_analyse/incidence_daily.csv", variable = "cases"),
  list(role = "time_frame", file = "03_model/model_fit.csv", variable = "in_window"),
  list(role = "effect_measure", file = "03_model/estimates.csv", variable = "estimate"),
  list(role = "missing_outcome_timing", file = "02_analyse/completeness_weekly.csv", variable = "prop_with_onset"),
  if (impute || nowcast) list(role = "missing_outcome_timing", file = "02_analyse/report_onset_counts.csv", variable = "date_onset"),
  if (nowcast) list(role = "missing_outcome_timing", file = "03_model/imputations.csv", variable = "expected_fraction"))
variables <- Filter(Negate(is.null), variables)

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
                  operational = list(definition = sprintf("%s on day t+1, t+1 within the time frame", if (by_report) "report" else "symptom onset"),
                                     onset_day_offset = 1L, variable = "02_analyse/incidence_daily.csv:date")),
  comparator = list(description = q$comparator$description,
                    operational = list(definition = sprintf("%s on day t, t within the time frame", if (by_report) "report" else "symptom onset"),
                                       onset_day_offset = 0L, variable = "02_analyse/incidence_daily.csv:date")),
  outcome = list(description = q$outcome$description,
                 operational = list(
                   definition = if (by_report) "number of population cases whose report date is known, per report day" else
                     paste0("number of population cases per onset day: cases whose onset date is known and within [plausible_onset_min, cutoff]",
                            if (impute) ", plus cases without an onset date whose onset is imputed from their report date (multiple imputation)" else "",
                            if (nowcast) "; on recent days divided by the estimated share already reported by the cutoff (nowcast, as an offset in the model)" else ""),
                   variable = if (impute || nowcast) "03_model/imputations.csv:cases" else "02_analyse/incidence_daily.csv:cases",
                   plausible_onset_min = ref$plausible_onset_min,
                   date_basis = oh$date_basis, missing_onset = oh$missing_onset, recent_days = oh$recent_days,
                   subject = subject, n_series = n_series,
                   adjustment = if (impute || nowcast) adj else NULL)),
  time_frame = list(auto = auto, start = if (auto) NULL else unlist(m$fit_window)[1],
                    start_rule = if (auto) sprintf("first %s date in the population", if (by_report) "report" else "onset") else "fixed in the spec",
                    end = format(tf_end), cutoff = format(cutoff), right_truncation_days = m$right_truncation_days,
                    end_rule = if (!auto) "fixed in the spec" else if (nowcast) "cutoff minus right-truncation days (the days before are nowcast)" else
                      "cutoff minus right-truncation days (reporting delay)"),
  effect_measure = list(id = q$effect_measure,
                        definition = sprintf("r such that E[cases(t+1)] / E[cases(t)] = exp(r) within the time frame (log incidence rate ratio per day), cases being %s", subject),
                        model = paste0(sprintf("log-linear quasi-Poisson regression of daily counts on %s day (glm, log link)", if (by_report) "report" else "onset"),
                                       if (nowcast) " with offset log(share already reported)" else "",
                                       if (n_series > 1) sprintf(", fitted to each of %d imputed series and pooled with Rubin's rules", n_series) else ""),
                        confidence_level = q$confidence_level, interval = if (n_series > 1) "Rubin (t, Barnard-Rubin df)" else "Wald",
                        derived = list(
                          list(name = "doubling_time / halving_time", definition = "log(2) / |r|, days"),
                          list(name = "R", definition = sprintf("(1 + r*theta)^k, gamma generation interval mean %s sd %s days (Wallinga-Lipsitch)",
                                                                m$generation_interval$mean, m$generation_interval$sd)))),
  missing_outcome_timing = list(
    event = if (by_report) "case in the population without a known report date" else "case in the population without a known, plausible onset date",
    handling = if (by_report) "excluded from the outcome counts (onset dates are not used); the share with an onset date is reported for information" else
      if (impute) sprintf("onset imputed %d times from the report date: delays (report - onset) drawn from cases with both dates reported within +-%s days, in the same district when it has at least %s such cases; cases without report date excluded; dependence of missingness on district, sex, age and report week reported",
                          as.integer(adj$imputations), adj$donor_window_days, adj$min_donors) else
      "excluded from the outcome counts; monitored by the share with onset date per report week and by district, sex and age",
    recent_days = if (nowcast) sprintf("nowcast: the share of cases with onset t already reported by the cutoff, F(cutoff - t), is estimated from cases with both dates (reverse-time estimator, delays up to %s days) and enters the model as offset log F; only the last %s days are left out",
                                       adj$max_delay_days, m$right_truncation_days) else
      sprintf("trim: the last %s days before the cutoff are left out of the time frame", m$right_truncation_days),
    consequence = sprintf("if %s, the verdict is uncertain_observation", drift_text)),
  observation_drift = list(completeness = drift_completeness, delay = drift_delay, rule = drift_text,
                           formal = "observation_drift_of in framework/formal/theory/core.smt2"),
  decision_rule = list(
    list(verdict = "uncertain_observation", condition = sprintf("observation drift detected (%s)", drift_text),
         licensed_claim = sprintf("the trend in %s may reflect reporting", subject)),
    list(verdict = "growing", condition = "no drift and lower bound of r > 0",
         licensed_claim = sprintf("%s are increasing", subject)),
    list(verdict = "declining", condition = "no drift and upper bound of r < 0",
         licensed_claim = sprintf("%s are decreasing", subject)),
    list(verdict = "uncertain", condition = "no drift and the interval of r includes 0",
         licensed_claim = sprintf("the trend in %s is uncertain", subject))),
  decision_rule_formal = "verdict_of and licensed_* in framework/formal/theory/core.smt2",
  not_licensed = "claims about the outbreak itself (growth or decline of infections) need stable case ascertainment, which these data cannot test",
  assumptions = Filter(Negate(is.null), list(
    list(text = "constant exponential growth within the time frame", testable = TRUE, checked_by = "first vs second half warning (03_model)"),
    if (drift_completeness) list(text = "stable share of cases with a known onset date", testable = TRUE, checked_by = "completeness_trend (03_model)"),
    if (drift_delay) list(text = "stable delay from onset to report over the time frame", testable = TRUE, checked_by = "delay_trend (03_model)"),
    if (impute) list(text = "onset dates are missing at random given the report date and district (cases without an onset date have the same delay distribution as cases with one, reported around the same day in the same district)",
                     testable = FALSE, checked_by = "not testable; 02_analyse/missingness.csv shows whether missingness depends on district, sex, age or report week"),
    if (nowcast) list(text = sprintf("delays longer than %s days are rare", adj$max_delay_days), testable = TRUE, checked_by = "share of delays above the maximum (03_model)"),
    if (by_report) list(text = "the reproduction number derived from growth by report date assumes a stable delay from infection to report", testable = TRUE, checked_by = "delay_trend (03_model), on cases with both dates"),
    list(text = "stable case ascertainment", testable = FALSE, checked_by = "not testable with linelist data"),
    list(text = "generation interval as in the spec", testable = FALSE, checked_by = "literature source stated in the spec"))),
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
         list(outcome = "not_assessable", condition = sprintf("observation drift detected (%s)", drift_text)),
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
  sprintf("**Outcome handling:** date basis `%s`; missing onset dates `%s`; recent days `%s`. Claims are about %s%s.",
          Q$outcome$operational$date_basis, Q$outcome$operational$missing_onset, Q$outcome$operational$recent_days,
          Q$outcome$operational$subject,
          if (Q$outcome$operational$n_series > 1) sprintf("; the model is fitted to %d series and pooled", Q$outcome$operational$n_series) else ""), "",
  sprintf("**Time frame:** %s to %s (%s; %s). Data cutoff %s, last %s days excluded.",
          Q$time_frame$start %||% "first onset", Q$time_frame$end, Q$time_frame$start_rule, Q$time_frame$end_rule,
          Q$time_frame$cutoff, Q$time_frame$right_truncation_days), "",
  sprintf("**Effect measure:** `%s` — %s. Model: %s; %s%% %s interval.", Q$effect_measure$id, Q$effect_measure$definition,
          Q$effect_measure$model, 100 * Q$effect_measure$confidence_level, Q$effect_measure$interval),
  paste0("Derived: ", paste(vapply(Q$effect_measure$derived, function(d) sprintf("%s = %s", d$name, d$definition), ""), collapse = "; "), "."), "",
  sprintf("**Missing outcome timing:** %s — %s. Recent days: %s. %s.", Q$missing_outcome_timing$event, Q$missing_outcome_timing$handling,
          Q$missing_outcome_timing$recent_days, sub("^i", "I", Q$missing_outcome_timing$consequence)), "",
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
    "- Assessment (fixed): supported if the whole 95% interval of r lies inside the region, contradicted if it lies wholly outside, inconclusive otherwise; not assessable if the observation process drifts (see the decision rule).", "") else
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
