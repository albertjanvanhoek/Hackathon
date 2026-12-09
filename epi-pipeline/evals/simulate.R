#!/usr/bin/env Rscript
# Generates synthetic outbreak linelists with KNOWN truth and PLANTED errors.
#   evals/cases/<case>/{raw.csv, truth_linelist.csv, truth.json, spec.yaml}
#   data/raw/example_linelist.csv  (the worked example)
# Run from the epi-pipeline/ folder:  Rscript evals/simulate.R
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })

template  <- read_yaml("specs/example_outbreak.yaml")
districts <- unlist(template$reference$districts)
gi <- template$model$generation_interval
R_from_r <- function(r) (1 + r * gi$sd^2 / gi$mean)^(gi$mean^2 / gi$sd^2)

simulate_case <- function(name, seed, r, lambda0, days, nb_size = Inf, err, start = as.Date("2026-01-05"),
                          onset_completeness = NULL,     # c(from, to): share with onset date rises over report time
                          delay = NULL,                  # v0.9: function(n) of report delays (default Poisson, mean 3)
                          onset_share_by_district = NULL,# v0.9: named share with an onset date per district
                          spec_edit = NULL,              # v0.9: function(spec) -> spec (outcome handling)
                          expected_verdict = NULL) {     # v0.9: verdict a correct analysis reaches, if not the default
  set.seed(seed)
  t <- 0:(days - 1)
  mu <- lambda0 * exp(r * t)
  counts <- if (is.finite(nb_size)) rnbinom(days, mu = mu, size = nb_size) else rpois(days, mu)
  onset  <- rep(start + t, counts)
  report <- onset + if (is.null(delay)) rpois(length(onset), 3) else delay(length(onset))
  cutoff <- start + days - 1
  keep <- report <= cutoff                       # cases not yet reported are invisible
  onset <- onset[keep]; report <- report[keep]
  n <- length(onset)

  truth <- data.frame(
    case_id = sprintf("C%05d", seq_len(n)),
    date_onset = onset, date_report = report,
    sex = sample(c("m", "f", "unknown"), n, TRUE, c(.49, .49, .02)),
    age_years = pmin(95, round(rgamma(n, shape = 2.2, scale = 16))),
    district = sample(districts, n, TRUE, c(.3, .25, .2, .15, .1)),
    stringsAsFactors = FALSE)

  raw <- data.frame(id = truth$case_id, onset = format(truth$date_onset),
                    reported = format(truth$date_report), sex = truth$sex,
                    age = as.character(truth$age_years), district = truth$district,
                    stringsAsFactors = FALSE)
  expected <- data.frame(case_id = truth$case_id, date_onset = format(truth$date_onset),
                         sex = truth$sex, age_years = truth$age_years, district = truth$district,
                         stringsAsFactors = FALSE)
  pick <- function(p) which(runif(n) < p)

  # mixed date formats (recoverable)
  i <- pick(err$date_format); f <- sample(c("%d/%m/%Y", "%Y%m%d"), length(i), TRUE)
  raw$onset[i] <- mapply(function(d, ff) format(d, ff), truth$date_onset[i], f)
  i <- pick(err$date_format); raw$reported[i] <- format(truth$date_report[i], "%d/%m/%Y")
  # missing onset (not recoverable)
  miss <- pick(err$missing_onset)
  if (!is.null(onset_completeness)) {     # observation process changes over time: not a data error
    p_with <- onset_completeness[1] + diff(onset_completeness) * as.numeric(truth$date_report - start) / (days - 1)
    miss <- union(miss, which(runif(n) > p_with))
  }
  if (!is.null(onset_share_by_district))   # missing at random given district (and report date)
    miss <- union(miss, which(runif(n) > onset_share_by_district[truth$district]))
  raw$onset[miss] <- ""; expected$date_onset[miss] <- ""
  # year typos in onset (must be detected and set to missing)
  corrupt <- setdiff(pick(err$year_typo), miss)
  raw$onset[corrupt] <- vapply(corrupt, function(k) {
    d <- truth$date_onset[k]; y <- sample(c(2016, 2062), 1)
    format(as.Date(paste0(y, format(d, "-%m-%d"))))
  }, "")
  expected$date_onset[corrupt] <- ""
  # sex code variants (recoverable)
  variants <- list(m = c("m", "M", "male", "Male", "1"), f = c("f", "F", "female", "Female", "2"),
                   unknown = c("", "U", "unknown", "9"))
  i <- pick(err$sex_variant)
  raw$sex[i] <- vapply(truth$sex[i], function(s) sample(variants[[s]], 1), "")
  # district: case/whitespace variants and one-letter typos (recoverable)
  i <- pick(err$district_case)
  raw$district[i] <- vapply(raw$district[i], function(d)
    sample(c(toupper(d), tolower(d), paste0(" ", d, "  ")), 1), "")
  i <- pick(err$district_typo)
  raw$district[i] <- vapply(raw$district[i], function(d) {
    k <- sample(2:nchar(d), 1); paste0(substr(d, 1, k), substr(d, k, nchar(d)))   # doubled letter
  }, "")
  # age as text (recoverable) and invalid ages (must become missing)
  i <- pick(err$age_text); raw$age[i] <- paste0(raw$age[i], sample(c("y", " years"), length(i), TRUE))
  bad <- pick(err$age_invalid); raw$age[bad] <- sample(c("-1", "150", "abc"), length(bad), TRUE)
  expected$age_years[bad] <- NA
  # duplicates with cosmetic differences (must be removed)
  dup <- pick(err$duplicate)
  dups <- raw[dup, ]
  dups$district <- toupper(dups$district)
  dups$id <- paste0(" ", tolower(dups$id))
  raw <- rbind(raw, dups)
  raw <- raw[sample(nrow(raw)), ]

  dir <- file.path("evals", "cases", name); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  write.csv(raw, file.path(dir, "raw.csv"), row.names = FALSE)
  write.csv(expected, file.path(dir, "truth_linelist.csv"), row.names = FALSE, na = "")
  tj <- list(case = name, seed = seed, growth_rate = r, R = R_from_r(r), lambda0 = lambda0,
             days = days, nb_size = if (is.finite(nb_size)) nb_size else "poisson",
             cutoff_date = format(cutoff), n_cases = n, n_raw_rows = nrow(raw),
             n_duplicates = length(dup), n_onset_corrupted = length(corrupt),
             n_onset_missing = length(miss), errors = err,
             completeness_drift = !is.null(onset_completeness),
             onset_completeness = if (is.null(onset_completeness)) "stable" else onset_completeness)
  if (!is.null(onset_share_by_district)) tj$onset_share_by_district <- as.list(onset_share_by_district)
  if (!is.null(delay)) tj$mean_delay <- mean(as.numeric(report - onset))
  if (!is.null(expected_verdict)) tj$expected_verdict <- expected_verdict
  write_json(tj, file.path(dir, "truth.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
  s <- template
  s$analysis$id <- name
  s$data$raw_path <- file.path(dir, "raw.csv")
  s$data$cutoff_date <- format(cutoff)
  s$fair$title <- paste("Evaluation case", name)       # question and fair blocks come from the template
  if (!is.null(spec_edit)) s <- spec_edit(s)
  write_yaml(s, file.path(dir, "spec.yaml"))
  invisible(file.path(dir, "raw.csv"))
}

light <- list(date_format = .05, missing_onset = .01, year_typo = .005, sex_variant = .1,
              district_case = .05, district_typo = .01, age_text = .05, age_invalid = .005, duplicate = .02)
heavy <- list(date_format = .3, missing_onset = .05, year_typo = .03, sex_variant = .5,
              district_case = .3, district_typo = .08, age_text = .3, age_invalid = .03, duplicate = .1)
medium <- lapply(light, function(x) x * 3)

simulate_case("clean_growth",       11, r = 0.07,  lambda0 = 2,  days = 45, err = light)
simulate_case("messy_growth",       12, r = 0.09,  lambda0 = 1,  days = 45, err = heavy)
simulate_case("overdispersed_slow", 13, r = 0.03,  lambda0 = 8,  days = 60, nb_size = 5, err = medium)
simulate_case("declining",          14, r = -0.05, lambda0 = 60, days = 50, err = medium)
# constant true incidence; only the share of cases with an onset date rises (25% -> 100%)
simulate_case("completeness_drift", 15, r = 0,     lambda0 = 20, days = 50, err = light,
              onset_completeness = c(0.25, 1))

# v0.9: messy observation processes and the outcome handling that answers them
long_delay <- function(n) rnbinom(n, mu = 6, size = 2)            # mean 6 days, long right tail
handling <- function(date_basis = NULL, missing_onset = NULL, recent_days = NULL, trunc = NULL) function(s) {
  s$question$outcome$date_basis <- date_basis; s$question$outcome$missing_onset <- missing_onset
  s$question$outcome$recent_days <- recent_days
  if (!is.null(trunc)) s$model$right_truncation_days <- as.integer(trunc)
  s
}
# about 25% with an onset date, depending on the district; long reporting delay: impute and nowcast.
# (Seed 16 drew a chance alarm of the delay-drift diagnostic, p = 0.024 on a stationary delay: the
# diagnostic's false-alarm rate is about 5% by design, see evals/calibration_adjusted.md. This case scores
# estimation, so it uses seed 18.)
simulate_case("missing_onset_nowcast", 18, r = 0.06, lambda0 = 3, days = 70, err = light, delay = long_delay,
              onset_share_by_district = c(North = 0.15, South = 0.25, East = 0.35, West = 0.3, Central = 0.4),
              spec_edit = handling(missing_onset = "impute", recent_days = "nowcast", trunc = 2))
# the completeness_drift case (constant incidence, onset share 25% -> 100%) with imputation: the
# artefact disappears, so a correct analysis finds no trend
simulate_case("completeness_drift_imputed", 15, r = 0, lambda0 = 20, days = 50, err = light,
              onset_completeness = c(0.25, 1), spec_edit = handling(missing_onset = "impute"),
              expected_verdict = "uncertain")
# no onset dates at all: count by report date
simulate_case("report_date_only", 17, r = 0.05, lambda0 = 4, days = 50,
              err = modifyList(light, list(missing_onset = 1)), spec_edit = handling(date_basis = "report", trunc = 1))

# the worked example used by specs/example_outbreak.yaml
ex <- simulate_case("example", 1, r = 0.08, lambda0 = 1, days = 50, err = medium)
dir.create("data/raw", recursive = TRUE, showWarnings = FALSE)
invisible(file.copy(ex, "data/raw/example_linelist.csv", overwrite = TRUE))
unlink("evals/cases/example", recursive = TRUE)
cat("Simulated 8 evaluation cases and data/raw/example_linelist.csv\n")
