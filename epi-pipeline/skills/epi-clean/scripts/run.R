#!/usr/bin/env Rscript
# epi-clean: raw linelist -> 01_clean/{clean.csv, ledger.csv, flags.csv, cleaning_report.json}
#   ledger.csv : EVERY transformation (original value, new value, rule, source row)
#   flags.csv  : only anomalies that need a human decision
# Reads the run's read-only snapshot of the raw data (spec$data$raw_path, set by the harness).

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "01_clean"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
ref <- spec$reference
fields <- c("case_id", "date_onset", "date_report", "sex", "age_years", "district")

raw <- read.csv(spec$data$raw_path, colClasses = "character", na.strings = character(0),
                check.names = FALSE, encoding = "UTF-8")
map <- spec$data$columns
missing_cols <- setdiff(unlist(map), names(raw))
if (length(missing_cols)) stop("Raw data lacks mapped columns: ", paste(missing_cols, collapse = ", "))

orig <- as.data.frame(lapply(map[fields], function(col) raw[[col]]), stringsAsFactors = FALSE)
names(orig) <- fields
df <- as.data.frame(lapply(orig, trimws), stringsAsFactors = FALSE)
df$row <- seq_len(nrow(df)) + 1L          # row number in the raw file (header = 1)
n_raw <- nrow(df)
rule <- as.data.frame(lapply(setNames(fields, fields), function(f) rep("", n_raw)), stringsAsFactors = FALSE)
set_rule <- function(idx, field, r) if (length(idx)) rule[idx, field] <<- r

flags <- list(); removed <- list()
flag <- function(idx, field, issue, raw_value, action) {
  if (!length(idx)) return(invisible())
  flags[[length(flags) + 1]] <<- data.frame(row = df$row[idx], case_id = df$case_id[idx], field = field,
                                            issue = issue, raw_value = raw_value, action = action)
}
remove_rows <- function(idx, r) {
  if (!length(idx)) return(invisible())
  removed[[length(removed) + 1]] <<- data.frame(row = df$row[idx], case_id = df$case_id[idx], field = "record",
                                                rule = r, from = orig$case_id[idx], to = "")
}

# 1. case ids ------------------------------------------------------------
df$case_id <- toupper(df$case_id)
set_rule(seq_len(n_raw), "case_id", "normalise_case_id")
no_id <- which(df$case_id == "")
flag(no_id, "case_id", "missing case id", "", "row excluded")
remove_rows(no_id, "excluded_missing_case_id")

# 2. duplicates (on normalised case id; first occurrence kept) ---------------
canon <- function(x) tolower(gsub("\\s+", " ", trimws(x)))
keep <- setdiff(seq_len(n_raw), no_id)
dup <- keep[duplicated(df$case_id[keep])]
for (i in dup) {
  first <- keep[match(df$case_id[i], df$case_id[keep])]
  others <- setdiff(fields, "case_id")
  differs <- others[canon(unlist(df[i, others])) != canon(unlist(df[first, others]))]
  if (length(differs)) flag(i, paste(differs, collapse = "+"), "conflicting duplicate",
                            paste(unlist(df[i, differs]), collapse = " | "), "removed, first record kept")
}
remove_rows(dup, "duplicate_removed")
keep <- setdiff(keep, dup)

# 3. dates ---------------------------------------------------------------
pad <- function(x) gsub("(?<![0-9])([0-9])(?![0-9])", "0\\1", x, perl = TRUE)
fmt_seen <- list()
parse_dates <- function(field) {
  x <- df[[field]]
  res <- as.Date(rep(NA_character_, length(x)))
  todo <- x != ""
  xp <- pad(x)
  for (f in spec$data$date_formats) {
    cand <- suppressWarnings(as.Date(xp, format = f))
    ok <- todo & !is.na(cand) & format(cand, f) == xp
    ok[is.na(ok)] <- FALSE
    res[ok] <- cand[ok]
    set_rule(which(ok), field, paste0("parse_date ", f))
    if (sum(ok[keep])) fmt_seen[[paste(field, f)]] <<- sum(ok[keep])
    todo <- todo & !ok
  }
  bad <- intersect(which(todo), keep)
  flag(bad, field, "unparseable date", x[bad], "set to missing")
  set_rule(bad, field, "set_missing_unparseable")
  res
}
onset  <- parse_dates("date_onset")
report <- parse_dates("date_report")
lo <- as.Date(ref$plausible_onset_min); hi <- as.Date(spec$data$cutoff_date)
for (field in c("date_onset", "date_report")) {
  d <- if (field == "date_onset") onset else report
  bad <- intersect(which(!is.na(d) & (d < lo | d > hi)), keep)
  flag(bad, field, paste("implausible", sub("date_", "", field), "date"), df[[field]][bad], "set to missing")
  set_rule(bad, field, "set_missing_implausible")
  d[bad] <- NA
  if (field == "date_onset") onset <- d else report <- d
}
rev_order <- intersect(which(!is.na(onset) & !is.na(report) & report < onset), keep)
flag(rev_order, "date_report", "report before onset", df$date_report[rev_order], "kept, needs review")

# 4. sex ------------------------------------------------------------------
sex_raw <- tolower(df$sex)
sex <- rep(NA_character_, n_raw)
for (code in names(ref$sex_codes)) sex[sex_raw %in% tolower(unlist(ref$sex_codes[[code]]))] <- code
unk <- intersect(which(is.na(sex)), keep)
flag(unk, "sex", "unrecognised sex code", df$sex[unk], "set to unknown")
set_rule(seq_len(n_raw), "sex", "map_sex_code"); set_rule(unk, "sex", "set_unknown_unrecognised")
sex[is.na(sex)] <- "unknown"

# 5. age --------------------------------------------------------------------
age_txt <- tolower(df$age_years)
m <- regmatches(age_txt, regexec("^([0-9]+(\\.[0-9]+)?)\\s*(y|yr|yrs|year|years|jaar)?$", age_txt))
age <- suppressWarnings(as.numeric(vapply(m, function(z) if (length(z)) z[2] else NA_character_, "")))
set_rule(seq_len(n_raw), "age_years", "parse_age")
bad <- intersect(which(df$age_years != "" & (is.na(age) | age < 0 | age > ref$age_max)), keep)
flag(bad, "age_years", "invalid age", df$age_years[bad], "set to missing")
set_rule(bad, "age_years", "set_missing_invalid")
age[bad] <- NA

# 6. district ---------------------------------------------------------------
districts <- unlist(ref$districts)
d_raw <- gsub("\\s+", " ", df$district)
district <- districts[match(tolower(d_raw), tolower(districts))]
set_rule(seq_len(n_raw), "district", "canonical_district")
for (i in intersect(which(is.na(district) & d_raw != ""), keep)) {
  dist <- adist(tolower(d_raw[i]), tolower(districts))[1, ]
  best <- which(dist == min(dist))
  if (min(dist) <= ref$district_max_edit_distance && length(best) == 1) {
    district[i] <- districts[best]; set_rule(i, "district", "fuzzy_district")
    flag(i, "district", "misspelled district", d_raw[i], paste("corrected to", districts[best]))
  } else {
    set_rule(i, "district", "set_unknown_unmatched")
    flag(i, "district", "unknown district", d_raw[i], "set to unknown")
  }
}
district[is.na(district)] <- "unknown"

# outputs ---------------------------------------------------------------------
clean_all <- data.frame(case_id = df$case_id,
                        date_onset = ifelse(is.na(onset), "", format(onset)),
                        date_report = ifelse(is.na(report), "", format(report)),
                        sex = sex, age_years = ifelse(is.na(age), "", as.character(age)),
                        district = district, stringsAsFactors = FALSE)
clean <- clean_all[keep, ]
write.csv(clean, file.path(out, "clean.csv"), row.names = FALSE, na = "")

# ledger: every field whose value differs from the original raw string, plus removed rows
led <- do.call(rbind, lapply(fields, function(f) {
  ch <- keep[clean_all[[f]][keep] != orig[[f]][keep]]
  if (!length(ch)) return(NULL)
  data.frame(row = df$row[ch], case_id = df$case_id[ch], field = f,
             rule = ifelse(rule[ch, f] == "", "normalise_whitespace", rule[ch, f]),
             from = orig[[f]][ch], to = clean_all[[f]][ch])
}))
ledger <- rbind(if (length(removed)) do.call(rbind, removed), led)
if (is.null(ledger)) ledger <- data.frame(row = integer(), case_id = character(), field = character(),
                                          rule = character(), from = character(), to = character())
ledger <- ledger[order(ledger$row, ledger$field), ]
write.csv(ledger, file.path(out, "ledger.csv"), row.names = FALSE)

flags_df <- if (length(flags)) do.call(rbind, flags) else
  data.frame(row = integer(), case_id = character(), field = character(),
             issue = character(), raw_value = character(), action = character())
write.csv(flags_df, file.path(out, "flags.csv"), row.names = FALSE)

write_json(list(
  n_raw = n_raw, n_excluded = length(no_id), n_duplicates_removed = length(dup), n_clean = nrow(clean),
  n_conflicting_duplicates = sum(flags_df$issue == "conflicting duplicate"),
  n_onset_missing_after_cleaning = sum(clean$date_onset == ""),
  n_transformations = nrow(ledger), transformations_by_rule = as.list(table(ledger$rule)),
  n_flags = nrow(flags_df), flags_by_issue = as.list(table(flags_df$issue)),
  date_formats_seen = fmt_seen),
  file.path(out, "cleaning_report.json"), auto_unbox = TRUE, pretty = TRUE)
cat(sprintf("clean: %d raw rows -> %d cases (%d duplicates, %d excluded); %d transformations, %d flags\n",
            n_raw, nrow(clean), length(dup), length(no_id), nrow(ledger), nrow(flags_df)))
