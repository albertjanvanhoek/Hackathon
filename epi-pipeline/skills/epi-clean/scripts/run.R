#!/usr/bin/env Rscript
# epi-clean: raw linelist -> 01_clean/{clean.csv, flags.csv, cleaning_report.json}
# Contract: see CONTRACTS.md. Never writes to the raw file.

suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "01_clean"); dir.create(out, recursive = TRUE, showWarnings = FALSE)
ref <- spec$reference

raw <- read.csv(spec$data$raw_path, colClasses = "character", na.strings = character(0),
                check.names = FALSE, encoding = "UTF-8")
map <- spec$data$columns
missing_cols <- setdiff(unlist(map), names(raw))
if (length(missing_cols)) stop("Raw data lacks mapped columns: ", paste(missing_cols, collapse = ", "))

df <- as.data.frame(lapply(map, function(col) trimws(raw[[col]])), stringsAsFactors = FALSE)
names(df) <- names(map)
df$row <- seq_len(nrow(df)) + 1L          # row number as seen in the raw file (header = 1)
n_raw <- nrow(df)

flags <- list()
flag <- function(idx, field, issue, raw_value, action) {
  if (!length(idx)) return(invisible())
  flags[[length(flags) + 1]] <<- data.frame(row = df$row[idx], case_id = df$case_id[idx],
    field = field, issue = issue, raw_value = raw_value, action = action)
}

# 1. case ids ------------------------------------------------------------
df$case_id <- toupper(df$case_id)
no_id <- which(df$case_id == "")
flag(no_id, "case_id", "missing case id", "", "row excluded")
excluded <- length(no_id)
if (excluded) df <- df[-no_id, ]

# 2. duplicates (on case id; first occurrence kept) ------------------------
canon <- function(x) tolower(gsub("\\s+", " ", trimws(x)))
dup <- which(duplicated(df$case_id))
conflicting <- 0L
for (i in dup) {
  first <- which(df$case_id == df$case_id[i])[1]
  fields <- setdiff(names(map), "case_id")
  differs <- fields[canon(unlist(df[i, fields])) != canon(unlist(df[first, fields]))]
  if (length(differs)) {
    conflicting <- conflicting + 1L
    flag(i, paste(differs, collapse = "+"), "conflicting duplicate",
         paste(unlist(df[i, differs]), collapse = " | "), "removed, first record kept")
  } else {
    flag(i, "case_id", "duplicate", df$case_id[i], "removed")
  }
}
n_dup <- length(dup)
if (n_dup) df <- df[-dup, ]

# 3. dates ---------------------------------------------------------------
pad <- function(x) gsub("(?<![0-9])([0-9])(?![0-9])", "0\\1", x, perl = TRUE)
fmt_seen <- list()
parse_dates <- function(x, field) {
  res <- as.Date(rep(NA_character_, length(x)))
  todo <- x != ""
  xp <- pad(x)
  for (f in spec$data$date_formats) {
    cand <- suppressWarnings(as.Date(xp, format = f))
    ok <- todo & !is.na(cand) & format(cand, f) == xp
    ok[is.na(ok)] <- FALSE
    res[ok] <- cand[ok]
    if (sum(ok)) fmt_seen[[paste(field, f)]] <<- sum(ok)
    todo <- todo & !ok
  }
  unparsed <- which(todo)
  flag(unparsed, field, "unparseable date", x[unparsed], "set to missing")
  res
}
onset  <- parse_dates(df$date_onset, "date_onset")
report <- parse_dates(df$date_report, "date_report")
lo <- as.Date(ref$plausible_onset_min); hi <- as.Date(spec$data$cutoff_date)
bad_onset <- which(!is.na(onset) & (onset < lo | onset > hi))
flag(bad_onset, "date_onset", "implausible onset date", df$date_onset[bad_onset], "set to missing")
onset[bad_onset] <- NA
bad_report <- which(!is.na(report) & (report < lo | report > hi))
flag(bad_report, "date_report", "implausible report date", df$date_report[bad_report], "set to missing")
report[bad_report] <- NA
rev_order <- which(!is.na(onset) & !is.na(report) & report < onset)
flag(rev_order, "date_report", "report before onset", df$date_report[rev_order], "kept, needs review")
n_onset_missing_raw <- sum(df$date_onset == "")

# 4. sex ------------------------------------------------------------------
sex_raw <- tolower(df$sex)
sex <- rep(NA_character_, length(sex_raw))
for (code in names(ref$sex_codes)) sex[sex_raw %in% tolower(unlist(ref$sex_codes[[code]]))] <- code
unk_sex <- which(is.na(sex))
flag(unk_sex, "sex", "unrecognised sex code", df$sex[unk_sex], "set to unknown")
sex[is.na(sex)] <- "unknown"

# 5. age --------------------------------------------------------------------
age_txt <- tolower(df$age_years)
m <- regmatches(age_txt, regexec("^([0-9]+(\\.[0-9]+)?)\\s*(y|yr|yrs|year|years|jaar)?$", age_txt))
age <- suppressWarnings(as.numeric(vapply(m, function(z) if (length(z)) z[2] else NA_character_, "")))
bad_age <- which(df$age_years != "" & (is.na(age) | age < 0 | age > ref$age_max))
flag(bad_age, "age_years", "invalid age", df$age_years[bad_age], "set to missing")
age[bad_age] <- NA

# 6. district ---------------------------------------------------------------
districts <- unlist(ref$districts)
d_raw <- gsub("\\s+", " ", df$district)
district <- districts[match(tolower(d_raw), tolower(districts))]
need <- which(is.na(district) & d_raw != "")
for (i in need) {
  dist <- adist(tolower(d_raw[i]), tolower(districts))[1, ]
  best <- which(dist == min(dist))
  if (min(dist) <= ref$district_max_edit_distance && length(best) == 1) {
    district[i] <- districts[best]
    flag(i, "district", "misspelled district", d_raw[i], paste("corrected to", districts[best]))
  } else {
    flag(i, "district", "unknown district", d_raw[i], "set to unknown")
  }
}
district[is.na(district)] <- "unknown"

# write outputs -------------------------------------------------------------
clean <- data.frame(case_id = df$case_id,
                    date_onset = ifelse(is.na(onset), "", format(onset)),
                    date_report = ifelse(is.na(report), "", format(report)),
                    sex = sex, age_years = age, district = district)
write.csv(clean, file.path(out, "clean.csv"), row.names = FALSE, na = "")
flags_df <- if (length(flags)) do.call(rbind, flags) else
  data.frame(row = integer(), case_id = character(), field = character(),
             issue = character(), raw_value = character(), action = character())
write.csv(flags_df, file.path(out, "flags.csv"), row.names = FALSE)

report_json <- list(
  n_raw = n_raw, n_excluded = excluded, n_duplicates_removed = n_dup,
  n_conflicting_duplicates = conflicting, n_clean = nrow(clean),
  n_onset_missing_in_raw = n_onset_missing_raw,
  n_onset_missing_after_cleaning = sum(clean$date_onset == ""),
  issues = as.list(table(flags_df$issue)),
  date_formats_seen = fmt_seen)
write_json(report_json, file.path(out, "cleaning_report.json"), auto_unbox = TRUE, pretty = TRUE)
cat(sprintf("clean: %d raw rows -> %d cases (%d duplicates removed, %d flags)\n",
            n_raw, nrow(clean), n_dup, nrow(flags_df)))
