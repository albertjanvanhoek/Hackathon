#!/usr/bin/env Rscript
# Validator for epi-protocol: re-derives the operational question from the spec and the data
# dictionary from contracts.yaml + dictionary.yaml, and compares with what the stage wrote.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("protocol")
spec <- V$spec; root <- Sys.getenv("EPI_ROOT", ".")
contracts <- yaml::read_yaml(file.path(root, "contracts.yaml"))
dict <- yaml::read_yaml(file.path(root, "dictionary.yaml"))
Q  <- jsonlite::fromJSON(V$path("00_protocol", "question.json"), simplifyVector = FALSE)
dd <- read.csv(V$path("00_protocol", "data_dictionary.csv"), colClasses = "character", na.strings = character(0))
dj <- jsonlite::fromJSON(V$path("00_protocol", "data_dictionary.json"), simplifyVector = FALSE)
md <- readLines(V$path("00_protocol", "protocol.md"), warn = FALSE)
is_all <- function(x) identical(x, "all") || identical(unlist(x), "all")
same_set <- function(a, b) setequal(unlist(a), unlist(b)) && length(unique(unlist(a))) == length(unlist(a))

V$safe("question_matches_spec", {
  q <- spec$question; p <- q$population; op <- Q$population$operational
  dom_d <- c(unlist(spec$reference$districts), "unknown"); dom_s <- names(spec$reference$sex_codes)
  cutoff <- as.Date(spec$data$cutoff_date); auto <- identical(spec$model$fit_window, "auto")
  end <- if (auto) cutoff - spec$model$right_truncation_days else as.Date(unlist(spec$model$fit_window))[2]
  identical(Q$text, q$text) && identical(Q$type, q$type) &&
    identical(isTRUE(op$districts_all), is_all(p$districts)) &&
    same_set(op$districts, if (is_all(p$districts)) dom_d else p$districts) &&
    identical(isTRUE(op$sex_all), is_all(p$sex)) && same_set(op$sex, if (is_all(p$sex)) dom_s else p$sex) &&
    identical(isTRUE(op$age_all), is_all(p$age_years)) &&
    (is_all(p$age_years) || isTRUE(all(as.numeric(unlist(op$age_range)) == as.numeric(unlist(p$age_years))))) &&
    identical(isTRUE(Q$time_frame$auto), auto) && identical(Q$time_frame$end, format(end)) &&
    identical(Q$effect_measure$id, q$effect_measure) && isTRUE(Q$effect_measure$confidence_level == q$confidence_level) &&
    identical(Q$exposure$operational$onset_day_offset - Q$comparator$operational$onset_day_offset, 1L)
}, "operational question re-derived from the spec")

V$safe("peco_complete", {
  el <- c("population", "exposure", "comparator", "outcome")
  all(vapply(el, function(e) nzchar(Q[[e]]$description %||% "") && length(Q[[e]]$operational) > 0, TRUE)) &&
    !is.null(Q$time_frame$end) && !is.null(Q$effect_measure$definition) && length(Q$decision_rule) == 4 &&
    !is.null(Q$missing_outcome_timing$handling) && length(Q$assumptions) >= 1 && length(Q$variables) >= 1
}, "P, E, C, O, time frame, effect measure, missing outcome timing, decision rule, assumptions, variables")

expected_cols <- function() {
  x <- list()
  for (st in contracts$stages) for (f in names(st$outputs)) {
    cols <- unlist(st$outputs[[f]]); if (length(cols)) x[[length(x) + 1]] <- paste(file.path(st$dir, f), cols)
  }
  c(unlist(x), paste("input/raw.csv", unname(unlist(spec$data$columns))))
}
V$safe("dictionary_matches_contract", {
  got <- paste(dd$file, dd$variable)
  setequal(got, expected_cols()) && !anyDuplicated(got) &&
    all(vapply(names(dict$tables), function(f) setequal(dd$variable[dd$file == f], names(dict$tables[[f]]$variables)), TRUE))
}, "every contract column (and raw mapped column) exactly once")

V$safe("peco_variables_in_dictionary", {
  pv <- vapply(Q$variables, function(v) paste(v$file, v$variable), "")
  length(pv) > 0 && all(pv %in% paste(dd$file, dd$variable))
})

V$safe("dictionary_csv_matches_json", {
  j <- unlist(lapply(dj$resources, function(r) vapply(r$schema$fields, function(f) paste(r$path, f$name,
         if (isTRUE(f[["x-categorical"]])) "categorical" else f$type), "")))
  identical(sort(j), sort(paste(dd$file, dd$variable, dd$type))) &&
    identical(dj$conformsTo, "https://specs.frictionlessdata.io/table-schema/")
})

V$safe("protocol_renders_question", {
  txt <- paste(md, collapse = "\n")
  all(vapply(c(Q$text, Q$population$description, Q$exposure$description, Q$comparator$description, Q$outcome$description),
             function(s) grepl(s, txt, fixed = TRUE), TRUE)) &&
    all(vapply(Q$decision_rule, function(d) grepl(paste0("`", d$verdict, "`"), txt, fixed = TRUE), TRUE))
})
# hypothesis: re-derived from the spec with the framework's own normaliser (framework/lib.R)
source(file.path(root, "framework", "lib.R"))
V$safe("hypothesis_matches_spec", {
  h <- spec$hypothesis; H <- Q$hypothesis
  if (is.null(h)) identical(H$present, FALSE) && any(grepl("^None: this analysis is descriptive", md)) else {
    reg <- normalise_region(h$region)
    isTRUE(H$present) && identical(H$id, h$id) && identical(as.integer(H$version), as.integer(h$version)) &&
      identical(H$statement, h$statement) && identical(H$rationale, h$rationale) && identical(H$parameter, "growth_rate") &&
      identical(H$estimand, spec$question$effect_measure) && identical(H$region$kind, reg$kind) &&
      isTRUE(all.equal(c(H$region$a, H$region$b), c(reg$a, reg$b))) && identical(H$region_text, region_text(reg)) &&
      isTRUE(all.equal(H$content, region_content(reg))) &&
      identical(H$revises %||% "", h$revises %||% "") && setequal(unlist(H$accounts_for), unlist(h$accounts_for)) &&
      any(md == sprintf("**%s, version %d:** %s", h$id, as.integer(h$version), h$statement))
  }
}, "hypothesis in question.json and protocol.md equals the spec")
V$finish()
