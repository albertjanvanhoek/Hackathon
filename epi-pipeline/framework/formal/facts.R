# Fact extraction for the formal layer: reads run artifacts and writes SMT-LIB declarations.
#
# Principle (as for validators): facts come from the most upstream source available and are
# extracted here, in protected framework code, never by the stage being verified. Where a
# fact is a stage's claim (an estimate, a verdict, a headline) it is the thing under test.
#
# Every function returns a character vector of SMT-LIB lines. Files read are recorded with
# their md5 in ctx$sources (written into formal/<set>.json).

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })

new_ctx <- function(spec, run_dir, root = Sys.getenv("EPI_ROOT", ".")) {
  ctx <- new.env()
  ctx$spec <- spec; ctx$run_dir <- run_dir; ctx$root <- root
  ctx$contracts <- read_yaml(file.path(root, "contracts.yaml"))
  ctx$sources <- list()
  ctx
}
src <- function(ctx, rel, base = c("run", "root")) {
  base <- match.arg(base)
  p <- if (base == "run") file.path(ctx$run_dir, rel) else file.path(ctx$root, rel)
  if (!file.exists(p)) stop("fact source missing: ", rel)
  ctx$sources[[paste0(if (base == "root") "code:" else "", rel)]] <- unname(tools::md5sum(p))
  p
}
read_chr <- function(p) read.csv(p, colClasses = "character", na.strings = character(0), check.names = FALSE)
day_int <- function(x) as.integer(as.Date(x))
is_iso <- function(x) grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x) &
  !is.na(suppressWarnings(as.Date(x, "%Y-%m-%d"))) & format(suppressWarnings(as.Date(x, "%Y-%m-%d"))) == x
def_const <- function(name, sort, value) sprintf("(define-const %s %s %s)", name, sort, value)
def_pred1 <- function(name, values, sort = "String", emit = smt_str)
  sprintf("(define-fun %s ((x %s)) Bool %s)", name, sort, smt_member("x", unique(values), emit))
monday_int <- function(d) d - ((d - 4L) %% 7L)

# relation over string tuples: (define-fun name ((a String) (b String)) Bool (or (and (= a ..) (= b ..)) ...))
def_relation <- function(name, df) {
  args <- paste0("a", seq_len(ncol(df)))
  sig <- paste(sprintf("(%s String)", args), collapse = " ")
  df <- unique(df)
  body <- if (!nrow(df)) "false" else {
    terms <- apply(df, 1, function(row) smt_and(sprintf("(= %s %s)", args, smt_str(row))))
    if (length(terms) == 1) terms else paste0("(or ", paste(terms, collapse = "\n    "), ")")
  }
  sprintf("(define-fun %s (%s) Bool\n  %s)", name, sig, body)
}

# ---- spec (every set except requirements) -------------------------------------------------
spec_facts <- function(ctx) {
  s <- ctx$spec; ref <- s$reference; m <- s$model
  pop <- s$question$population
  if (is.null(pop)) stop("spec has no question.population")
  fw <- m$fit_window; auto <- identical(fw, "auto")
  fwd <- if (auto) c(0L, 0L) else day_int(unlist(fw))
  bands <- as.numeric(unlist(ref$age_bands))
  all_or <- function(x) identical(x, "all") || identical(unlist(x), "all")
  age <- pop$age_years; age_all <- all_or(age); age_rng <- if (age_all) c(0, 0) else as.numeric(unlist(age))
  stages <- vapply(ctx$contracts$stages, `[[`, "", "name")
  c(";; ---- spec facts (input/spec.yaml) ----",
    def_const("onset_min", "Int", smt_day(ref$plausible_onset_min)),
    def_const("cutoff", "Int", smt_day(s$data$cutoff_date)),
    def_const("age_max", "Real", smt_real(ref$age_max)),
    def_const("trunc_days", "Int", smt_int(m$right_truncation_days)),
    def_const("gi_mean", "Real", smt_real(m$generation_interval$mean)),
    def_const("gi_sd", "Real", smt_real(m$generation_interval$sd)),
    def_const("drift_threshold", "Real", smt_real(m$completeness_drift_threshold)),
    def_const("fit_window_auto", "Bool", smt_bool(auto)),
    def_const("fit_w0", "Int", smt_int(fwd[1])), def_const("fit_w1", "Int", smt_int(fwd[2])),
    def_const("n_age_bands", "Int", smt_int(length(bands))),
    smt_table_fun("age_band", seq_along(bands) - 1L, bands, smt_real, "0.0", value_sort = "Real"),
    def_pred1("ref_district", unlist(ref$districts)),
    "(define-fun dom_district ((d String)) Bool (or (ref_district d) (= d \"unknown\")))",
    def_pred1("dom_sex", names(ref$sex_codes)),
    def_const("pop_districts_all", "Bool", smt_bool(all_or(pop$districts))),
    def_pred1("pop_district_listed", if (all_or(pop$districts)) character() else unlist(pop$districts)),
    def_const("pop_sex_all", "Bool", smt_bool(all_or(pop$sex))),
    def_pred1("pop_sex_listed", if (all_or(pop$sex)) character() else unlist(pop$sex)),
    def_const("pop_age_all", "Bool", smt_bool(age_all)),
    def_const("pop_age_lo", "Real", smt_real(age_rng[1])), def_const("pop_age_hi", "Real", smt_real(age_rng[2])),
    def_pred1("is_stage", stages),
    def_pred1("is_checkpoint", unlist(s$checkpoints)),
    outcome_handling_facts(s))
}

# ---- outcome handling (v0.9): codes of question.outcome and the model.adjustment parameters ----------------
# date_basis 0 onset / 1 report; missing_onset 0 exclude / 1 impute; recent_days 0 trim / 1 nowcast.
# Absent fields take their defaults (the v0.8 behaviour); unknown values get code -1 (refused by Z3).
HANDLING_CODES <- list(date_basis = c(onset = 0L, report = 1L), missing_onset = c(exclude = 0L, impute = 1L),
                       recent_days = c(trim = 0L, nowcast = 1L))
ADJUSTMENT_DEFAULTS <- list(imputations = 20, max_delay_days = 28, donor_window_days = 7, min_donors = 10,
                            seed = 1, delay_drift_days = 2)
handling_code <- function(k, v) {
  codes <- HANDLING_CODES[[k]]; if (is.null(v)) return(codes[[1]])
  if (is.character(v) && length(v) == 1 && v %in% names(codes)) codes[[v]] else -1L
}
handling_codes_of <- function(outcome) setNames(lapply(names(HANDLING_CODES), function(k) handling_code(k, outcome[[k]])), names(HANDLING_CODES))
outcome_handling_facts <- function(s) {
  h <- handling_codes_of(s$question$outcome)
  a <- s$model$adjustment %||% list(); val <- function(k) as.numeric(a[[k]] %||% ADJUSTMENT_DEFAULTS[[k]])
  c(def_const("oh_basis", "Int", smt_int(h$date_basis)), def_const("oh_missing", "Int", smt_int(h$missing_onset)),
    def_const("oh_recent", "Int", smt_int(h$recent_days)),
    def_const("adj_imputations", "Int", smt_int(val("imputations"))), def_const("adj_max_delay", "Int", smt_int(val("max_delay_days"))),
    def_const("adj_donor_window", "Int", smt_int(val("donor_window_days"))), def_const("adj_min_donors", "Int", smt_int(val("min_donors"))),
    def_const("adj_delay_drift_days", "Real", smt_real(val("delay_drift_days"))),
    # the number of series the model fits: M imputations when anything is imputed or nowcast, else 1
    def_const("adj_M", "Int", smt_int(if (h$missing_onset == 1L || h$recent_days == 1L) val("imputations") else 1)))
}

# ---- protocol --------------------------------------------------------------------------------
contract_columns <- function(ctx) {
  rows <- list()
  for (st in ctx$contracts$stages) for (f in names(st$outputs)) {
    cols <- unlist(st$outputs[[f]])
    if (length(cols)) rows[[length(rows) + 1]] <- data.frame(f = file.path(st$dir, f), c = cols)
  }
  rows[[length(rows) + 1]] <- data.frame(f = "input/raw.csv", c = unname(unlist(ctx$spec$data$columns)))
  do.call(rbind, rows)
}

dictionary_tables <- function(path) {
  dd <- fromJSON(path, simplifyVector = FALSE)
  rows <- list(); vals <- list(); cat_rows <- list()
  for (res in dd$resources) for (fld in res$schema$fields) {
    rows[[length(rows) + 1]] <- data.frame(f = res$path, c = fld$name)
    enum <- unlist(fld$constraints$enum)
    if (identical(fld[["x-categorical"]], TRUE)) cat_rows[[length(cat_rows) + 1]] <- data.frame(f = res$path, c = fld$name)
    if (length(enum)) vals[[length(vals) + 1]] <- data.frame(f = res$path, c = fld$name, v = as.character(enum))
  }
  bind <- function(x, n) if (length(x)) do.call(rbind, x) else as.data.frame(setNames(replicate(n, character(), FALSE), letters[1:n]))
  list(cols = bind(rows, 2), values = bind(vals, 3), categorical = bind(cat_rows, 2))
}

protocol_facts <- function(ctx) {
  q <- fromJSON(src(ctx, "00_protocol/question.json"), simplifyVector = FALSE)
  op <- q$population$operational
  dd <- dictionary_tables(src(ctx, "00_protocol/data_dictionary.json"))
  pv <- do.call(rbind, lapply(q$variables, function(v) data.frame(f = v$file, c = v$variable)))
  tf <- q$time_frame
  age_all <- isTRUE(op$age_all); rng <- if (age_all) c(0, 0) else as.numeric(unlist(op$age_range))
  c(";; ---- protocol facts (00_protocol/question.json, data_dictionary.json; contracts.yaml) ----",
    sprintf("(define-fun q_pop_district ((d String)) Bool (or %s %s))", smt_bool(isTRUE(op$districts_all)),
            smt_member("d", unlist(op$districts))),
    sprintf("(define-fun q_pop_sex ((s String)) Bool (or %s %s))", smt_bool(isTRUE(op$sex_all)), smt_member("s", unlist(op$sex))),
    def_const("q_pop_age_all", "Bool", smt_bool(age_all)),
    def_const("q_pop_age_lo", "Real", smt_real(rng[1])), def_const("q_pop_age_hi", "Real", smt_real(rng[2])),
    def_const("exposure_offset", "Int", smt_int(q$exposure$operational$onset_day_offset)),
    def_const("comparator_offset", "Int", smt_int(q$comparator$operational$onset_day_offset)),
    def_const("q_tf_auto", "Bool", smt_bool(isTRUE(tf$auto))),
    def_const("q_tf_start", "Int", if (isTRUE(tf$auto)) "0" else smt_day(tf$start)),
    def_const("q_tf_end", "Int", smt_day(tf$end)),
    def_relation("dict_col", dd$cols), def_relation("contract_col", contract_columns(ctx)),
    def_relation("peco_var", pv), def_relation("dict_categorical", dd$categorical),
    def_relation("dict_value", dd$values),
    question_handling_facts(q),
    hypothesis_facts(q))
}
# the outcome handling as written in 00_protocol/question.json (v0.9)
question_handling_facts <- function(q) {
  op <- q$outcome$operational
  h <- handling_codes_of(list(date_basis = op$date_basis %||% "onset", missing_onset = op$missing_onset %||% "exclude",
                              recent_days = op$recent_days %||% "trim"))
  c(def_const("q_oh_basis", "Int", smt_int(h$date_basis)), def_const("q_oh_missing", "Int", smt_int(h$missing_onset)),
    def_const("q_oh_recent", "Int", smt_int(h$recent_days)),
    def_const("q_n_series", "Int", smt_int(op$n_series %||% 1L)),
    def_const("q_drift_completeness", "Bool", smt_bool(isTRUE(q$observation_drift$completeness %||% TRUE))),
    def_const("q_drift_delay", "Bool", smt_bool(isTRUE(q$observation_drift$delay %||% FALSE))))
}
# the hypothesis as stated in 00_protocol/question.json (v0.8)
hypothesis_facts <- function(q) {
  h <- q$hypothesis; present <- isTRUE(h$present)
  kinds <- c(at_least = 1L, at_most = 2L, between = 3L, outside = 4L)
  k <- if (present && !is.null(h$region$kind) && h$region$kind %in% names(kinds)) kinds[[h$region$kind]] else 0L
  c(def_const("has_hypothesis", "Bool", smt_bool(present)),
    def_const("h_kind", "Int", smt_int(k)),
    def_const("h_a", "Real", smt_real(if (present) h$region$a else 0)),
    def_const("h_b", "Real", smt_real(if (present) h$region$b else 0)),
    def_const("h_about_effect_measure", "Bool",
              smt_bool(present && identical(h$parameter, "growth_rate") && identical(h$estimand, q$effect_measure$id) &&
                       identical(q$effect_measure$id, "log_incidence_rate_ratio_per_day"))))
}

# ---- clean -------------------------------------------------------------------------------------
clean_facts <- function(ctx) {
  raw <- read_chr(src(ctx, "input/raw.csv"))
  ids <- toupper(trimws(raw[[ctx$spec$data$columns$case_id]]))
  led <- read_chr(src(ctx, "01_clean/ledger.csv"))
  cl <- read_chr(src(ctx, "01_clean/clean.csv"))
  age_txt <- cl$age_years[cl$age_years != ""]
  age <- suppressWarnings(as.numeric(age_txt))
  dates <- function(x) { x <- x[x != ""]; ok <- is_iso(x); list(n = length(x), bad = sum(!ok), d = day_int(x[ok])) }
  on <- dates(cl$date_onset); rp <- dates(cl$date_report)
  rng <- function(v) if (length(v)) range(v) else c(0, 0)
  c(";; ---- clean facts (input/raw.csv, 01_clean/clean.csv, 01_clean/ledger.csv) ----",
    def_const("n_raw", "Int", smt_int(nrow(raw))),
    def_const("n_raw_no_id", "Int", smt_int(sum(ids == ""))),
    def_const("n_raw_distinct_ids", "Int", smt_int(length(unique(ids[ids != ""])))),
    def_const("n_ledger_duplicates", "Int", smt_int(sum(led$field == "record" & led$rule == "duplicate_removed"))),
    def_const("n_ledger_no_id", "Int", smt_int(sum(led$field == "record" & led$rule == "excluded_missing_case_id"))),
    def_const("n_clean", "Int", smt_int(nrow(cl))),
    def_const("n_clean_distinct_ids", "Int", smt_int(length(unique(cl$case_id)))),
    def_pred1("seen_district", cl$district), def_pred1("seen_sex", cl$sex),
    def_const("n_age_nonnumeric", "Int", smt_int(sum(is.na(age)))),
    def_const("n_age_known", "Int", smt_int(sum(!is.na(age)))),
    def_const("age_seen_min", "Real", smt_real(rng(age[!is.na(age)])[1])),
    def_const("age_seen_max", "Real", smt_real(rng(age[!is.na(age)])[2])),
    def_const("n_onset_known", "Int", smt_int(length(on$d))), def_const("n_onset_not_iso", "Int", smt_int(on$bad)),
    def_const("onset_seen_min", "Int", smt_int(rng(on$d)[1])), def_const("onset_seen_max", "Int", smt_int(rng(on$d)[2])),
    def_const("n_report_known", "Int", smt_int(length(rp$d))), def_const("n_report_not_iso", "Int", smt_int(rp$bad)),
    def_const("report_seen_min", "Int", smt_int(rng(rp$d)[1])), def_const("report_seen_max", "Int", smt_int(rng(rp$d)[2])))
}

# ---- analyse ---------------------------------------------------------------------------------------
# Distinct record patterns of clean.csv with their multiplicity; the population predicate is
# applied to them by Z3, not here.
record_patterns <- function(cl) {
  age <- suppressWarnings(as.numeric(cl$age_years))
  on <- ifelse(cl$date_onset == "", NA, day_int(ifelse(cl$date_onset == "", "1970-01-01", cl$date_onset)))
  rp <- ifelse(cl$date_report == "", NA, day_int(ifelse(cl$date_report == "", "1970-01-01", cl$date_report)))
  key <- data.frame(d = cl$district, s = cl$sex, ak = !is.na(age), a = ifelse(is.na(age), 0, age),
                    on = on, rp = rp, rw = ifelse(is.na(rp), NA, monday_int(rp)), stringsAsFactors = FALSE)
  k <- do.call(paste, c(lapply(key, function(x) ifelse(is.na(x), "NA", as.character(x))), sep = "\r"))
  first <- !duplicated(k)
  out <- key[first, ]; out$n <- as.integer(table(factor(k, levels = k[first])))
  out
}
pop_term <- function(p, n = p$n)
  sprintf("(ite (in_population %s %s %s %s) %s 0)", smt_str(p$d), smt_str(p$s), ifelse(p$ak, "true", "false"),
          smt_real(p$a), smt_int(n))
grouped_fun <- function(name, keys, groups) {
  # groups: list of character vectors of terms, one per key
  sums <- vapply(groups, smt_sum, "")
  smt_table_fun(name, keys, sums, identity, "0")
}

analyse_facts <- function(ctx) {
  cl <- read_chr(src(ctx, "01_clean/clean.csv"))
  p <- record_patterns(cl)
  smry <- fromJSON(src(ctx, "02_analyse/summary.json"))
  dl <- read.csv(src(ctx, "02_analyse/incidence_daily.csv"), colClasses = c("character", "numeric"))
  wk <- read.csv(src(ctx, "02_analyse/incidence_weekly.csv"), colClasses = c("character", "character", "numeric"))
  cp <- read.csv(src(ctx, "02_analyse/completeness_weekly.csv"), colClasses = c("character", "character", "numeric", "numeric", "numeric"))
  dd <- day_int(dl$date); wd <- day_int(wk$week_start); cw <- day_int(cp$report_week_start)
  po <- p[!is.na(p$on), ]; pr <- p[!is.na(p$rw), ]
  on_days <- sort(unique(po$on)); rw_weeks <- sort(unique(pr$rw))
  # v0.9: the outcome date is the onset date, or the report date when the spec counts by report date
  by_report <- handling_codes_of(ctx$spec$question$outcome)$date_basis == 1L
  rp_days <- sort(unique(pr$rp))
  roc <- read.csv(src(ctx, "02_analyse/report_onset_counts.csv"), colClasses = c("character", "character", "character", "numeric"))
  ro_on <- ifelse(roc$date_onset == "", NA, day_int(ifelse(roc$date_onset == "", "1970-01-01", roc$date_onset)))
  ro_rp <- ifelse(roc$date_report == "", NA, day_int(ifelse(roc$date_report == "", "1970-01-01", roc$date_report)))
  ro_on_days <- sort(unique(ro_on[!is.na(ro_on)])); ro_weeks <- sort(unique(monday_int(ro_rp[!is.na(ro_rp)])))
  ms <- read.csv(src(ctx, "02_analyse/missingness.csv"), colClasses = c("character", "character", "numeric", "numeric", "numeric", "character"))
  str_fun <- function(name, keys, values) smt_table_fun(name, keys, values, smt_int, "0", arg_sort = "String", emit_key = smt_str)
  grp_str <- function(name, keys, col, with_onset)
    smt_table_fun(name, keys, vapply(keys, function(k) { x <- p[p[[col]] == k & (if (with_onset) !is.na(p$on) else TRUE), ]
                                                           if (nrow(x)) smt_sum(pop_term(x)) else "0" }, ""),
                  identity, "0", arg_sort = "String", emit_key = smt_str)
  ms_rows <- function(v) ms[ms$variable == v, ]
  c(";; ---- analyse facts (01_clean/clean.csv record patterns; 02_analyse outputs) ----",
    sprintf(";; %d records in %d distinct patterns", nrow(cl), nrow(p)),
    def_const("pop_count", "Int", smt_sum(pop_term(p))),
    def_const("pop_onset_count", "Int", smt_sum(pop_term(po))),
    grouped_fun("pop_onset_on", on_days, lapply(on_days, function(d) pop_term(po[po$on == d, ]))),
    grouped_fun("pop_report_on", rp_days, lapply(rp_days, function(d) pop_term(pr[pr$rp == d, ]))),
    sprintf("(define-fun pop_outcome_on ((x Int)) Int (%s x))", if (by_report) "pop_report_on" else "pop_onset_on"),
    def_const("pop_missing_with_report", "Int", { x <- pr[is.na(pr$on), ]; if (nrow(x)) smt_sum(pop_term(x)) else "0" }),
    # 02_analyse/report_onset_counts.csv aggregated three ways
    def_const("ro_total", "Int", smt_int(sum(roc$cases))),
    def_const("ro_missing_with_report", "Int", smt_int(sum(roc$cases[is.na(ro_on) & !is.na(ro_rp)]))),
    def_const("ro_min_cases", "Int", smt_int(if (nrow(roc)) min(roc$cases) else 1)),
    smt_table_fun("ro_onset_on", ro_on_days, vapply(ro_on_days, function(d) sum(roc$cases[!is.na(ro_on) & ro_on == d]), 0), smt_int, "0"),
    smt_table_fun("ro_report_week_n", ro_weeks, vapply(ro_weeks, function(w) sum(roc$cases[!is.na(ro_rp) & monday_int(ro_rp) == w]), 0), smt_int, "0"),
    # 02_analyse/missingness.csv rows for district and sex, against the predicate's counts
    def_pred1("ms_district_level", ms_rows("district")$level), def_pred1("ms_sex_level", ms_rows("sex")$level),
    str_fun("ms_district_n", ms_rows("district")$level, ms_rows("district")$n_cases),
    str_fun("ms_district_k", ms_rows("district")$level, ms_rows("district")$n_with_onset),
    str_fun("ms_sex_n", ms_rows("sex")$level, ms_rows("sex")$n_cases),
    str_fun("ms_sex_k", ms_rows("sex")$level, ms_rows("sex")$n_with_onset),
    grp_str("pop_district_n", unique(c(p$d, ms_rows("district")$level)), "d", FALSE),
    grp_str("pop_district_k", unique(c(p$d, ms_rows("district")$level)), "d", TRUE),
    grp_str("pop_sex_n", unique(c(p$s, ms_rows("sex")$level)), "s", FALSE),
    grp_str("pop_sex_k", unique(c(p$s, ms_rows("sex")$level)), "s", TRUE),
    grouped_fun("pop_report_week_n", rw_weeks, lapply(rw_weeks, function(w) pop_term(pr[pr$rw == w, ]))),
    grouped_fun("pop_report_week_k", rw_weeks, lapply(rw_weeks, function(w) { x <- pr[pr$rw == w & !is.na(pr$on), ]
                                                                                 if (nrow(x)) pop_term(x) else character() })),
    def_const("reported_n_cases", "Int", smt_int(smry$n_cases)),
    def_const("reported_n_with_onset", "Int", smt_int(smry$n_with_onset)),
    def_const("day_first", "Int", smt_int(min(dd))), def_const("day_last", "Int", smt_int(max(dd))),
    def_const("n_daily_rows", "Int", smt_int(length(dd))), def_const("n_daily_distinct", "Int", smt_int(length(unique(dd)))),
    smt_table_fun("daily", dd, dl$cases, smt_int, "0"), def_pred1("has_daily_row", dd, "Int", smt_int),
    def_const("n_weekly_rows", "Int", smt_int(length(wd))), def_const("n_weekly_distinct", "Int", smt_int(length(unique(wd)))),
    smt_table_fun("weekly", wd, wk$cases, smt_int, "0"), def_pred1("is_week_start", wd, "Int", smt_int),
    def_const("n_comp_rows", "Int", smt_int(length(cw))), def_const("n_comp_distinct", "Int", smt_int(length(unique(cw)))),
    def_pred1("comp_week", cw, "Int", smt_int),
    smt_table_fun("comp_n", cw, cp$n_cases, smt_int, "0"), smt_table_fun("comp_k", cw, cp$n_with_onset, smt_int, "0"),
    smt_table_fun("comp_prop", cw, cp$prop_with_onset, smt_real, "0.0", value_sort = "Real"))
}

# ---- model -------------------------------------------------------------------------------------------
model_facts <- function(ctx) {
  est <- read.csv(src(ctx, "03_model/estimates.csv"))
  rep <- fromJSON(src(ctx, "03_model/model_report.json"))
  dl <- read.csv(src(ctx, "02_analyse/incidence_daily.csv"), colClasses = c("character", "numeric"))
  one <- function(p) { r <- est[est$parameter %in% p, ]; if (nrow(r)) r[1, ] else data.frame(parameter = p[1], estimate = 0, lower = 0, upper = 0) }
  g <- one("growth_rate"); R <- one("R"); du <- one(c("doubling_time", "halving_time"))
  fin <- function(x) if (is.finite(x)) smt_real(x) else "0.0"
  for (v in c(g$estimate, g$lower, g$upper, R$estimate, R$lower, R$upper))
    if (!is.finite(v)) stop("non-finite growth rate or R in estimates.csv")
  win <- day_int(unlist(rep$fit_window))
  c(";; ---- model facts (03_model/estimates.csv, model_report.json; 02_analyse/incidence_daily.csv) ----",
    def_const("n_estimate_rows", "Int", smt_int(nrow(est))),
    def_const("n_param_growth", "Int", smt_int(sum(est$parameter == "growth_rate"))),
    def_const("n_param_duration", "Int", smt_int(sum(est$parameter %in% c("doubling_time", "halving_time")))),
    def_const("n_param_R", "Int", smt_int(sum(est$parameter == "R"))),
    def_const("r_est", "Real", smt_real(g$estimate)), def_const("r_lo", "Real", smt_real(g$lower)),
    def_const("r_hi", "Real", smt_real(g$upper)),
    def_const("R_est", "Real", smt_real(R$estimate)), def_const("R_lo", "Real", smt_real(R$lower)),
    def_const("R_hi", "Real", smt_real(R$upper)),
    def_const("dur_is_doubling", "Bool", smt_bool(du$parameter == "doubling_time")),
    def_const("dur_est_inf", "Bool", smt_bool(is.infinite(du$estimate))), def_const("dur_est", "Real", fin(du$estimate)),
    def_const("dur_lo_inf", "Bool", smt_bool(is.infinite(du$lower))), def_const("dur_lo", "Real", fin(du$lower)),
    def_const("dur_hi_inf", "Bool", smt_bool(is.infinite(du$upper))), def_const("dur_hi", "Real", fin(du$upper)),
    def_const("win0", "Int", smt_int(win[1])), def_const("win1", "Int", smt_int(win[2])),
    def_const("report_trunc_days", "Int", smt_int(rep$right_truncation_days)),
    def_const("series_first", "Int", smt_int(min(day_int(dl$date)))),
    model_adjustment_facts(ctx, rep, dl))
}

# v0.9: the series the model was fitted to (03_model/imputations.csv), grouped by day and by imputation
# (the grouping is extraction; every value is a sum of the file's own numbers, added up by Z3), the
# model's own account of the outcome handling and of the drift diagnostics (model_report.json), and
# 02_analyse. Per-row identities are checked by the stage validator; Z3 works on the grouped tables,
# which stay small (days x imputations would not: Z3 cannot search tables of thousands of rows).
lit_sum <- function(v) smt_sum(smt_int(v))
model_adjustment_facts <- function(ctx, rep, dl) {
  imp <- read.csv(src(ctx, "03_model/imputations.csv"), colClasses = c("numeric", "character", "numeric", "numeric", "numeric"))
  roc <- read.csv(src(ctx, "02_analyse/report_onset_counts.csv"), colClasses = c("character", "character", "character", "numeric"))
  h <- handling_codes_of(rep$outcome_handling)
  ids <- sort(unique(imp$imputation)); x <- day_int(imp$date); days <- sort(unique(x))
  before <- as.numeric(unlist(rep$adjustment$imputed_before_series))
  by_day <- function(f) vapply(days, function(d) f(imp[x == d, ]), "")
  c(";; ---- v0.9: 03_model/imputations.csv grouped by day and imputation; model_report.json; 02_analyse ----",
    def_const("rep_oh_basis", "Int", smt_int(h$date_basis)), def_const("rep_oh_missing", "Int", smt_int(h$missing_onset)),
    def_const("rep_oh_recent", "Int", smt_int(h$recent_days)), def_const("rep_n_series", "Int", smt_int(rep$n_series %||% 1)),
    def_const("n_imp_ids", "Int", smt_int(length(ids))),
    def_const("imp_min_id", "Int", smt_int(min(ids))), def_const("imp_max_id", "Int", smt_int(max(ids))),
    def_const("n_imp_rows", "Int", smt_int(nrow(imp))),
    def_const("n_imp_distinct", "Int", smt_int(nrow(unique(data.frame(imp$imputation, x))))),
    def_const("n_series_days", "Int", smt_int(nrow(dl))),
    smt_table_fun("daily", day_int(dl$date), dl$cases, smt_int, "0"),
    def_pred1("imp_day", days, "Int", smt_int),
    smt_table_fun("day_rows", days, by_day(function(r) smt_int(nrow(r))), identity, "0"),
    smt_table_fun("day_known_sum", days, by_day(function(r) lit_sum(r$cases - r$imputed)), identity, "0"),
    smt_table_fun("day_imputed_sum", days, by_day(function(r) lit_sum(r$imputed)), identity, "0"),
    smt_table_fun("day_p_sum", days, by_day(function(r) smt_sum(smt_real(r$expected_fraction), "0.0")), identity, "0.0", value_sort = "Real"),
    smt_table_fun("day_p_min", days, by_day(function(r) smt_real(min(r$expected_fraction))), identity, "0.0", value_sort = "Real"),
    smt_table_fun("day_p_max", days, by_day(function(r) smt_real(max(r$expected_fraction))), identity, "0.0", value_sort = "Real"),
    smt_table_fun("imp_imputed_total", ids, vapply(ids, function(m) lit_sum(imp$imputed[imp$imputation == m]), ""), identity, "0"),
    smt_table_fun("imp_before", seq_along(before), before, smt_int, "(- 1)"),
    def_const("ro_missing_with_report", "Int", smt_int(sum(roc$cases[roc$date_onset == "" & roc$date_report != ""]))),
    def_const("rep_completeness_drift", "Bool", smt_bool(isTRUE(rep$completeness_trend$drift))),
    def_const("rep_delay_drift", "Bool", smt_bool(isTRUE(rep$delay_trend$drift))),
    def_const("rep_observation_drift", "Bool", smt_bool(isTRUE(rep$observation_drift))))
}

# ---- visualise -----------------------------------------------------------------------------------------
visualise_facts <- function(ctx) {
  ep <- read.csv(src(ctx, "04_visualise/epicurve_data.csv"), colClasses = c("character", "character", "numeric", "character"))
  wk <- read.csv(src(ctx, "02_analyse/incidence_weekly.csv"), colClasses = c("character", "character", "numeric"))
  dl <- read.csv(src(ctx, "02_analyse/incidence_daily.csv"), colClasses = c("character", "numeric"))
  ew <- day_int(ep$week_start); wd <- day_int(wk$week_start)
  c(";; ---- visualise facts (04_visualise/epicurve_data.csv; 02_analyse incidence) ----",
    def_const("n_epi_rows", "Int", smt_int(length(ew))), def_const("n_epi_distinct", "Int", smt_int(length(unique(ew)))),
    def_pred1("epi_week", ew, "Int", smt_int),
    smt_table_fun("epi_cases", ew, ep$cases, smt_int, "0"),
    smt_table_fun("epi_incomplete", ew, startsWith(ep$status, "incomplete"), smt_bool, "false", value_sort = "Bool"),
    def_const("epi_total", "Int", smt_sum(sprintf("(epi_cases %s)", smt_int(unique(ew))))),
    smt_table_fun("weekly", wd, wk$cases, smt_int, "0"), def_pred1("is_week_start", wd, "Int", smt_int),
    def_const("daily_total", "Int", smt_sum(smt_int(dl$cases))))
}

# ---- report ----------------------------------------------------------------------------------------------
classify_claims <- function(md) {
  k <- match("## Key finding", md); h <- if (is.na(k)) "" else md[k + 2]
  txt <- paste(md, collapse = "\n")
  list(claim_increasing = grepl("are increasing", h, fixed = TRUE),
       claim_decreasing = grepl("are decreasing", h, fixed = TRUE),
       claim_uncertain = grepl("is uncertain", h, fixed = TRUE),
       claim_reporting_artifact = grepl("may reflect reporting", h, fixed = TRUE),
       claim_outbreak_growing = grepl("\\boutbreak (is|was|has been) (still )?(growing|increasing|spreading|expanding|accelerating)",
                                      txt, ignore.case = TRUE),
       claim_outbreak_declining = grepl("\\boutbreak (is|was|has been) (now )?(declining|decreasing|shrinking|subsiding|waning)",
                                        txt, ignore.case = TRUE))
}

report_facts <- function(ctx) {
  est <- read.csv(src(ctx, "03_model/estimates.csv"))
  rep <- fromJSON(src(ctx, "03_model/model_report.json"))
  res <- fromJSON(src(ctx, "05_report/results.json"))
  md <- readLines(src(ctx, "05_report/report.md"), warn = FALSE)
  g <- est[est$parameter == "growth_rate", ][1, ]
  verdicts <- c("uncertain_observation", "growing", "declining", "uncertain")
  known <- length(res$verdict) == 1 && res$verdict %in% verdicts
  cl <- classify_claims(md)
  c(";; ---- report facts (03_model estimates and diagnostic; 05_report/results.json and report.md) ----",
    def_const("r_lo", "Real", smt_real(g$lower)), def_const("r_hi", "Real", smt_real(g$upper)),
    # the verdict's drift flag: the model's observation_drift (v0.9), checked by the model obligations against the protocol's rule
    def_const("drift", "Bool", smt_bool(if (!is.null(rep$observation_drift)) isTRUE(rep$observation_drift) else isTRUE(rep$completeness_trend$drift))),
    def_const("reported_verdict_known", "Bool", smt_bool(known)),
    def_const("reported_verdict", "Verdict", if (known) res$verdict else "uncertain"),
    vapply(names(cl), function(n) def_const(n, "Bool", smt_bool(cl[[n]])), ""),
    hypothesis_facts(fromJSON(src(ctx, "00_protocol/question.json"), simplifyVector = FALSE)),
    {
      outcomes <- c(none = "h_none", not_assessable = "h_not_assessable", supported = "h_supported",
                    contradicted = "h_contradicted", inconclusive = "h_inconclusive")
      ho <- res$hypothesis$outcome; hk <- length(ho) == 1 && ho %in% names(outcomes)
      c(def_const("reported_h_outcome_known", "Bool", smt_bool(hk)),
        def_const("reported_h_outcome", "HypOutcome", if (hk) outcomes[[ho]] else "h_none"))
    })
}

# ---- package ---------------------------------------------------------------------------------------------
sha256_file <- function(p) {
  tool <- if (nzchar(Sys.which("sha256sum"))) c("sha256sum") else c("shasum", "-a", "256")
  out <- system2(tool[1], c(tool[-1], shQuote(p)), stdout = TRUE)
  sub("\\s.*$", "", out[1])
}
ROCRATE_SPEC <- "https://w3id.org/ro/crate/1.2"
PROCESS_RUN_CRATE <- "https://w3id.org/ro/wfrun/process/0.5"

as_ids <- function(x) {
  if (is.null(x)) return(character())
  if (!is.null(x[["@id"]])) return(x[["@id"]])
  unlist(lapply(x, function(e) if (is.list(e)) e[["@id"]] else e))
}
types_of <- function(e) unlist(e[["@type"]])

# the run's recorded configuration (manifest.json: components); absent = everything on (v0.3 and earlier)
component_enabled <- function(ctx, t) {
  p <- file.path(ctx$run_dir, "manifest.json")
  if (!file.exists(p)) return(TRUE)
  m <- fromJSON(p, simplifyVector = FALSE)
  is.null(m$components) || !identical(m$components[[t]], FALSE)
}

package_facts <- function(ctx) {
  crate <- file.path(ctx$run_dir, "06_package", "crate")
  meta_path <- src(ctx, "06_package/crate/ro-crate-metadata.json")
  files <- list.files(crate, recursive = TRUE, all.files = TRUE, no.. = TRUE)
  g <- fromJSON(meta_path, simplifyVector = FALSE)[["@graph"]]
  byid <- setNames(g, vapply(g, function(e) e[["@id"]] %||% "", ""))
  desc <- byid[["ro-crate-metadata.json"]]; root <- byid[["./"]]
  file_ents <- Filter(function(e) "File" %in% types_of(e) && !startsWith(e[["@id"]], "#") &&
                        !grepl("^[a-z]+://", e[["@id"]]), g)
  fids <- vapply(file_ents, function(e) utils::URLdecode(e[["@id"]]), "")
  ck_ok <- vapply(seq_along(file_ents), function(i) {
    p <- file.path(crate, fids[i]); e <- file_ents[[i]]
    file.exists(p) && identical(e$sha256, sha256_file(p)) && identical(as.numeric(e$contentSize), as.numeric(file.size(p)))
  }, TRUE)
  tables <- files[grepl("\\.csv$", files)]
  tcols <- do.call(rbind, c(list(data.frame(f = character(), c = character())), lapply(tables, function(t)
    data.frame(f = t, c = names(read.csv(file.path(crate, t), nrows = 1, check.names = FALSE, colClasses = "character"))))))
  has_vars <- tables[vapply(tables, function(t) { e <- byid[[t]]; !is.null(e) && length(e$variableMeasured) > 0 }, TRUE)]
  dd <- if (file.exists(file.path(crate, "00_protocol/data_dictionary.json")))
    dictionary_tables(file.path(crate, "00_protocol/data_dictionary.json"))$cols else data.frame(f = character(), c = character())
  sets <- c("spec", "learning", "protocol", "clean", "analyse", "model", "visualise", "report")
  inc <- sets[vapply(sets, function(s) all(file.exists(file.path(crate, "formal", paste0(s, c(".smt2", ".out", ".json"))))), TRUE)]
  passed <- inc[vapply(inc, function(s) isTRUE(fromJSON(file.path(crate, "formal", paste0(s, ".json")))$passed), TRUE)]
  sem_inc <- sets[vapply(sets, function(s) all(file.exists(file.path(crate, "semantic", paste0(s, c(".kg.nt", ".report.ttl", ".json"))))), TRUE)]
  sem_passed <- sem_inc[vapply(sem_inc, function(s) { r <- fromJSON(file.path(crate, "semantic", paste0(s, ".json")), simplifyVector = FALSE)
    isTRUE(r$passed) && length(r$checks) > 0 && all(vapply(r$checks, function(c) isTRUE(c$passed), TRUE)) }, TRUE)]
  withheld <- sub("^#withheld/", "", grep("^#withheld/", names(byid), value = TRUE))
  stages <- vapply(ctx$contracts$stages, `[[`, "", "name"); prior <- stages[seq_len(match("package", stages) - 1)]
  complete_action <- function(s) {
    a <- byid[[paste0("#action/", s)]]
    !is.null(a) && "CreateAction" %in% types_of(a) && length(as_ids(a$instrument)) > 0 && length(as_ids(a$object)) > 0 &&
      length(as_ids(a$result)) > 0 && !is.null(a$startTime) && !is.null(a$endTime)
  }
  nonempty <- function(x) !is.null(x) && length(unlist(x)) > 0 && all(nzchar(unlist(x)))
  c(";; ---- package facts (06_package/crate: files, ro-crate-metadata.json, tables, formal results) ----",
    def_pred1("crate_file", files), def_pred1("described_file", fids),
    def_pred1("checksum_ok", fids[ck_ok]),
    def_pred1("table_file", tables), def_relation("table_col", tcols), def_pred1("has_variables", has_vars),
    def_relation("dict_col", dd),
    def_const("conforms_rocrate_1_2", "Bool", smt_bool(ROCRATE_SPEC %in% as_ids(desc$conformsTo))),
    def_const("conforms_process_run_crate", "Bool", smt_bool(PROCESS_RUN_CRATE %in% as_ids(root$conformsTo))),
    def_const("has_name", "Bool", smt_bool(nonempty(root$name))),
    def_const("has_description", "Bool", smt_bool(nonempty(root$description))),
    def_const("has_date_published", "Bool", smt_bool(nonempty(root$datePublished))),
    def_const("has_license", "Bool", smt_bool(length(as_ids(root$license)) > 0)),
    def_const("has_creator", "Bool", smt_bool(length(as_ids(root$creator)) > 0 && all(as_ids(root$creator) %in% names(byid)))),
    def_const("has_keywords", "Bool", smt_bool(nonempty(root$keywords))),
    def_const("has_research_question", "Bool", smt_bool("#research-question" %in% as_ids(root$about) && !is.null(byid[["#research-question"]]))),
    def_pred1("formal_set_included", inc), def_pred1("formal_set_passed", passed),
    def_pred1("semantic_set_included", sem_inc), def_pred1("semantic_set_passed", sem_passed),
    def_const("validator_enabled", "Bool", smt_bool(component_enabled(ctx, "validator"))),
    def_const("semantic_enabled", "Bool", smt_bool(component_enabled(ctx, "semantic"))),
    def_const("row_level_include", "Bool", smt_bool(identical(ctx$spec$fair$row_level_data, "include"))),
    def_pred1("withheld", withheld),
    def_pred1("prior_stage", prior), def_pred1("action_for_stage", prior[vapply(prior, complete_action, TRUE)]))
}

# ---- requirements (no run) ---------------------------------------------------------------------------------
verification_refs <- function(root) {
  contracts <- read_yaml(file.path(root, "contracts.yaml"))
  checks <- unlist(lapply(contracts$stages, function(s) paste0(s$name, "/", unlist(s$required_checks))))
  obl <- unlist(lapply(list.files(file.path(root, "framework/formal/theory"), "\\.smt2$", full.names = TRUE), function(f)
    { ob <- parse_obligations(readLines(f)); if (nrow(ob)) paste0(sub("\\.smt2$", "", basename(f)), "/", ob$id) }))
  pr <- readLines(file.path(root, "tests/adversarial/probes.R"))
  probes <- sub('.*probe\\("([A-Za-z0-9_]+)".*', "\\1", grep('^probe\\("', pr, value = TRUE))
  sem <- unlist(lapply(contracts$stages, function(s) if (length(s$semantic)) paste0(s$name, "/", unlist(s$semantic))))
  list(check = checks, obligation = obl, probe = probes, semantic = sem)
}

requirements_facts <- function(ctx) {
  rq <- read_yaml(src(ctx, "requirements.yaml", "root"))$requirements
  refs <- verification_refs(ctx$root)
  ok_ref <- function(x) {
    kind <- sub(":.*$", "", x); val <- sub("^[a-z]+:", "", x)
    switch(kind, check = val %in% refs$check, obligation = val %in% refs$obligation, probe = val %in% refs$probe,
           semantic = val %in% refs$semantic,
           script = file.exists(file.path(ctx$root, val)), FALSE)
  }
  ids <- vapply(rq, `[[`, "", "id")
  impl <- vapply(rq, function(r) length(r$implemented_by) > 0 && all(file.exists(file.path(ctx$root, unlist(r$implemented_by)))), TRUE)
  ver <- vapply(rq, function(r) length(r$verified_by) > 0 && all(vapply(unlist(r$verified_by), ok_ref, TRUE)), TRUE)
  ctx$requirement_detail <- lapply(rq, function(r) list(
    id = r$id, missing_files = unlist(r$implemented_by)[!file.exists(file.path(ctx$root, unlist(r$implemented_by)))],
    unresolved = unlist(r$verified_by)[!vapply(unlist(r$verified_by), ok_ref, TRUE)]))
  c(";; ---- requirements facts (requirements.yaml; files, contracts, theory, probes) ----",
    def_pred1("req", ids),
    def_relation("req_group", data.frame(r = ids, g = vapply(rq, `[[`, "", "group"))),
    def_pred1("implemented", ids[impl]), def_pred1("verified", ids[ver]))
}

# ---- architecture (no run) --------------------------------------------------------------------------------
architecture_facts <- function(ctx) {
  arch <- read_yaml(src(ctx, "architecture.yaml", "root"))
  rq <- read_yaml(file.path(ctx$root, "requirements.yaml"))$requirements
  lib <- readLines(file.path(ctx$root, "framework", "lib.R"))
  tline <- grep("^COMPONENT_TOGGLES <- ", lib, value = TRUE)
  harness <- if (length(tline)) eval(parse(text = sub("^COMPONENT_TOGGLES <- ", "", tline[1]))) else character()
  comps <- arch$components
  id <- vapply(comps, `[[`, "", "id")
  status <- vapply(comps, function(c) c$status %||% "", "")
  tog <- vapply(comps, function(c) if (is.null(c$toggle)) "" else c$toggle, "")
  impl <- vapply(comps, function(c) length(c$implemented_by) > 0 && all(file.exists(file.path(ctx$root, unlist(c$implemented_by)))), TRUE)
  rel <- function(field) { d <- do.call(rbind, c(list(data.frame(a = character(), b = character())), lapply(comps, function(c)
    if (length(c[[field]])) data.frame(a = c$id, b = unlist(c[[field]]))))); d }
  c(";; ---- architecture facts (architecture.yaml, requirements.yaml, framework/lib.R) ----",
    def_pred1("comp", id), def_pred1("active", id[status == "active"]), def_pred1("planned", id[status == "planned"]),
    def_pred1("has_toggle", id[nzchar(tog)]),
    def_relation("toggle_of", data.frame(a = id[nzchar(tog)], b = tog[nzchar(tog)])),
    def_pred1("model_toggle", tog[nzchar(tog)]), def_pred1("harness_toggle", harness),
    def_relation("guarantees", rel("guarantees")), def_pred1("req", vapply(rq, `[[`, "", "id")),
    def_pred1("implemented", id[impl]), def_pred1("gate_step", unlist(arch$stage_gate)),
    def_relation("audits", rel("audits")))
}

# ---- learning (v0.8): the spec's hypothesis against the knowledge ledger snapshot ----------------------
ledger_canonical <- function(e) as.character(jsonlite::toJSON(e[setdiff(names(e), "hash")], auto_unbox = TRUE, digits = NA, null = "null"))
sha256_text <- function(x) { f <- tempfile(); on.exit(unlink(f)); writeBin(charToRaw(enc2utf8(x)), f); sha256_file(f) }
read_ledger <- function(p) {
  if (!file.exists(p) || !file.size(p)) return(list())
  lapply(readLines(p, warn = FALSE)[nzchar(readLines(p, warn = FALSE))], function(l) jsonlite::fromJSON(l, simplifyVector = FALSE))
}
ledger_chain_ok <- function(L) {
  prev <- "genesis"
  for (i in seq_along(L)) {
    e <- L[[i]]
    if (!identical(e$seq, i) || !identical(e$prev, prev) || !identical(e$hash, sha256_text(ledger_canonical(e)))) return(FALSE)
    prev <- e$hash
  }
  TRUE
}
learning_facts <- function(ctx) {
  L <- read_ledger(src(ctx, "input/ledger.jsonl"))
  h <- ctx$spec$hypothesis; present <- !is.null(h)
  kinds <- c(at_least = 1L, at_most = 2L, between = 3L, outside = 4L)
  reg_of <- function(region) { k <- intersect(names(region), names(kinds)); v <- as.numeric(unlist(region[[k[1]]])); if (length(v) == 1) v <- c(v, v)
                               list(kind = k[1], a = v[1], b = v[2]) }
  reg <- if (present) reg_of(h$region) else list(kind = "at_least", a = 0, b = 0)
  id <- if (present) h$id else ""; ver <- if (present) as.integer(h$version) else 0L
  lin <- Filter(function(e) identical(e$hypothesis$id, id), L)
  max_v <- if (length(lin)) max(vapply(lin, function(e) as.integer(e$hypothesis$version), 1L)) else 0L
  same_region <- function(r1, r2) identical(r1$kind, r2$kind) && isTRUE(all.equal(c(r1$a, r1$b), c(r2$a, r2$b)))
  same_v <- Filter(function(e) identical(as.integer(e$hypothesis$version), ver), lin)
  is_rev <- present && !is.null(h$revises)
  rev_v <- if (is_rev) suppressWarnings(as.integer(sub("^.*@", "", h$revises))) else 0L
  if (is.na(rev_v)) rev_v <- -1L
  parent <- Filter(function(e) identical(as.integer(e$hypothesis$version), rev_v), lin)
  cited <- unlist(h$accounts_for)
  run_ids <- vapply(L, function(e) e$run_id, "")
  lin_ids <- vapply(lin, function(e) e$run_id, "")
  n <- length(L); idx <- seq_len(n) - 1L
  num <- function(f) vapply(L, function(e) as.numeric(f(e)), 1)
  c(";; ---- learning facts (input/spec.yaml hypothesis; input/ledger.jsonl) ----",
    def_const("has_hypothesis", "Bool", smt_bool(present)),
    def_const("h_kind", "Int", smt_int(kinds[[reg$kind]])),
    def_const("h_a", "Real", smt_real(reg$a)), def_const("h_b", "Real", smt_real(reg$b)),
    def_const("h_version", "Int", smt_int(ver)),
    def_const("h_is_revision", "Bool", smt_bool(is_rev)),
    def_const("revises_version", "Int", smt_int(rev_v)),
    def_const("id_in_ledger", "Bool", smt_bool(length(lin) > 0)),
    def_const("ledger_max_version", "Int", smt_int(max_v)),
    def_const("same_version_region_equal", "Bool",
              smt_bool(length(same_v) > 0 && all(vapply(same_v, function(e) same_region(e$hypothesis$region, reg), TRUE)))),
    def_const("parent_known", "Bool", smt_bool(length(parent) > 0)),
    def_const("p_kind", "Int", smt_int(if (length(parent)) kinds[[parent[[1]]$hypothesis$region$kind]] else 0L)),
    def_const("p_a", "Real", smt_real(if (length(parent)) parent[[1]]$hypothesis$region$a else 0)),
    def_const("p_b", "Real", smt_real(if (length(parent)) parent[[1]]$hypothesis$region$b else 0)),
    def_const("ledger_chain_valid", "Bool", smt_bool(ledger_chain_ok(L))),
    def_const("citations_resolved", "Bool", smt_bool(all(cited %in% lin_ids))),
    def_const("ev_n", "Int", smt_int(n)),
    smt_table_fun("ev_lo", idx, num(function(e) e$estimate$lower), smt_real, "0.0", value_sort = "Real"),
    smt_table_fun("ev_hi", idx, num(function(e) e$estimate$upper), smt_real, "0.0", value_sort = "Real"),
    smt_table_fun("ev_drift", idx, vapply(L, function(e) isTRUE(e$drift), TRUE), smt_bool, "false", value_sort = "Bool"),
    smt_table_fun("ev_lineage", idx, vapply(L, function(e) identical(e$hypothesis$id, id), TRUE), smt_bool, "false", value_sort = "Bool"),
    smt_table_fun("ev_cited", idx, run_ids %in% cited, smt_bool, "false", value_sort = "Bool"))
}

FORMAL_SETS <- list(
  spec         = list(spec = TRUE,  facts = function(ctx) character()),
  learning     = list(spec = FALSE, facts = learning_facts),
  protocol     = list(spec = TRUE,  facts = protocol_facts),
  clean        = list(spec = TRUE,  facts = clean_facts),
  analyse      = list(spec = TRUE,  facts = analyse_facts),
  model        = list(spec = TRUE,  facts = model_facts),
  visualise    = list(spec = TRUE,  facts = visualise_facts),
  report       = list(spec = FALSE, facts = report_facts),
  package      = list(spec = FALSE, facts = package_facts),
  requirements = list(spec = FALSE, facts = requirements_facts),
  architecture = list(spec = FALSE, facts = architecture_facts))
