#!/usr/bin/env Rscript
# epi-analyse: clean linelist -> 02_analyse/{incidence_daily.csv, incidence_weekly.csv,
#                                            completeness_weekly.csv, report_onset_counts.csv,
#                                            missingness.csv, summary.json}
# Everything is computed over the PECO population (00_protocol/question.json). The outcome date is
# the onset date, or the report date when the question counts by report date (v0.9).
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "02_analyse"); dir.create(out, recursive = TRUE, showWarnings = FALSE)

clean_all <- read.csv(file.path(run_dir, "01_clean", "clean.csv"), colClasses = "character",
                      na.strings = character(0))
# population restriction (P of the PECO question)
Q <- fromJSON(file.path(run_dir, "00_protocol", "question.json"))
pop <- Q$population$operational
by_report <- identical(Q$outcome$operational$date_basis, "report")
age_all_rec <- suppressWarnings(as.numeric(clean_all$age_years))
in_pop <- rep(TRUE, nrow(clean_all))
if (!isTRUE(pop$districts_all)) in_pop <- in_pop & clean_all$district %in% pop$districts
if (!isTRUE(pop$sex_all)) in_pop <- in_pop & clean_all$sex %in% pop$sex
if (!isTRUE(pop$age_all)) in_pop <- in_pop & !is.na(age_all_rec) & age_all_rec >= pop$age_range[1] & age_all_rec <= pop$age_range[2]
clean <- clean_all[in_pop, ]
onset <- as.Date(clean$date_onset[clean$date_onset != ""])
outcome_date <- if (by_report) as.Date(clean$date_report[clean$date_report != ""]) else onset
if (!length(outcome_date)) stop(sprintf("no population case has a known %s date", if (by_report) "report" else "onset"))
cutoff <- as.Date(spec$data$cutoff_date)
iso_monday <- function(d) d - (as.integer(format(d, "%u")) - 1L)

# daily incidence by outcome date (onset, or report), zeros filled up to the cutoff
days  <- seq(min(outcome_date), cutoff, by = "day")
daily <- data.frame(date = days, cases = as.integer(table(factor(as.character(outcome_date), levels = as.character(days)))))
write.csv(transform(daily, date = format(date)), file.path(out, "incidence_daily.csv"), row.names = FALSE)

# ISO weeks (Monday start)
wk <- iso_monday(daily$date)
weekly <- aggregate(cases ~ week_start, data = data.frame(week_start = wk, cases = daily$cases), FUN = sum)
weekly$iso_week <- format(weekly$week_start, "%G-W%V")
weekly <- weekly[, c("week_start", "iso_week", "cases")]
write.csv(transform(weekly, week_start = format(week_start)), file.path(out, "incidence_weekly.csv"), row.names = FALSE)

# observation diagnostic: share of cases with a known onset date, by week of REPORT.
# A trend here can create an apparent epidemic trend in onset-based incidence.
has_rep <- clean$date_report != ""
rep_wk <- iso_monday(as.Date(clean$date_report[has_rep]))
with_on <- clean$date_onset[has_rep] != ""
comp <- aggregate(cbind(n_cases = 1L, n_with_onset = as.integer(with_on)) ~ report_week_start,
                  data = data.frame(report_week_start = rep_wk, with_on), FUN = sum)
comp$iso_week <- format(comp$report_week_start, "%G-W%V")
comp$prop_with_onset <- round(comp$n_with_onset / comp$n_cases, 4)
comp <- comp[order(comp$report_week_start), c("report_week_start", "iso_week", "n_cases", "n_with_onset", "prop_with_onset")]
write.csv(transform(comp, report_week_start = format(report_week_start)), file.path(out, "completeness_weekly.csv"), row.names = FALSE)

# cases by report date, onset date and district (aggregated): the input of onset imputation and
# nowcasting in 03_model, so that no row-level table is needed downstream
roc <- aggregate(cases ~ date_report + date_onset + district,
                 data = data.frame(date_report = clean$date_report, date_onset = clean$date_onset,
                                   district = clean$district, cases = 1L), FUN = sum)
roc <- roc[order(roc$date_report, roc$date_onset, roc$district), c("date_report", "date_onset", "district", "cases")]
write.csv(roc, file.path(out, "report_onset_counts.csv"), row.names = FALSE)

# missingness of the onset date by district, sex, age band and report week, with a likelihood-ratio
# test (logistic regression) per variable: does the chance of having an onset date depend on it?
bands <- unlist(spec$reference$age_bands)
age <- suppressWarnings(as.numeric(clean$age_years))
age_band <- cut(age, breaks = bands, right = FALSE, include.lowest = TRUE)
has_on <- clean$date_onset != ""
groups <- list(district = clean$district, sex = clean$sex,
               age_band = ifelse(is.na(age_band), "unknown", as.character(age_band)),
               report_week = ifelse(clean$date_report == "", "unknown",
                                    format(iso_monday(as.Date(ifelse(clean$date_report == "", "1970-01-01", clean$date_report))))))
lr_p <- function(y, g) {
  if (length(unique(g)) < 2 || length(unique(y)) < 2) return(NA_real_)
  f1 <- suppressWarnings(glm(y ~ factor(g), family = binomial)); f0 <- glm(y ~ 1, family = binomial)
  pchisq(max(0, deviance(f0) - deviance(f1)), df = length(unique(g)) - 1, lower.tail = FALSE)
}
miss <- do.call(rbind, lapply(names(groups), function(v) {
  g <- groups[[v]]; lv <- sort(unique(g))
  n <- as.integer(table(factor(g, levels = lv))); k <- as.integer(tapply(has_on, factor(g, levels = lv), sum))
  data.frame(variable = v, level = lv, n_cases = n, n_with_onset = k, prop_with_onset = round(k / n, 4),
             p_value = signif(lr_p(as.integer(has_on), g), 6))
}))
write.csv(miss, file.path(out, "missingness.csv"), row.names = FALSE, na = "")

# descriptive summary
tab <- function(x) as.list(table(x, useNA = "no"))
mv <- function(v) { m <- miss[miss$variable == v, ]; if (nrow(m)) m$p_value[1] else NA }
write_json(list(
  n_records_clean = nrow(clean_all), n_outside_population = sum(!in_pop),
  n_cases = nrow(clean), n_with_onset = length(onset), n_missing_onset = nrow(clean) - length(onset),
  n_without_report_date = sum(!has_rep), n_missing_onset_with_report = sum(!has_on & has_rep),
  date_basis = if (by_report) "report" else "onset",
  first_outcome_date = format(min(outcome_date)), last_outcome_date = format(max(outcome_date)),
  first_onset = if (length(onset)) format(min(onset)) else NA, last_onset = if (length(onset)) format(max(onset)) else NA,
  cutoff_date = format(cutoff),
  missingness_p = list(district = mv("district"), sex = mv("sex"), age_band = mv("age_band"), report_week = mv("report_week")),
  median_age = median(age, na.rm = TRUE), n_missing_age = sum(is.na(age)),
  by_sex = tab(clean$sex), by_district = tab(clean$district),
  by_age_band = c(tab(age_band), list(missing = sum(is.na(age))))),
  file.path(out, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat(sprintf("analyse: %d cases, %d with onset, outcome by %s date, %d weeks\n", nrow(clean), length(onset),
            if (by_report) "report" else "onset", nrow(weekly)))
