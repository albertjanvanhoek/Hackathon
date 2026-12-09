#!/usr/bin/env Rscript
# Validator for epi-clean. Recomputes from the raw snapshot; never trusts cleaning_report.json.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("clean")
spec <- V$spec; ref <- spec$reference
fields <- c("case_id", "date_onset", "date_report", "sex", "age_years", "district")

clean  <- read.csv(V$path("01_clean", "clean.csv"), colClasses = "character", na.strings = character(0), check.names = FALSE)
ledger <- read.csv(V$path("01_clean", "ledger.csv"), colClasses = "character", na.strings = character(0), check.names = FALSE)
raw    <- read.csv(spec$data$raw_path, colClasses = "character", na.strings = character(0), check.names = FALSE)
orig   <- as.data.frame(lapply(spec$data$columns[fields], function(col) raw[[col]]), stringsAsFactors = FALSE)
names(orig) <- fields

V$check("columns_match_contract", identical(names(clean), fields), paste(names(clean), collapse = ","))

# independent reconciliation of raw rows and case ids
ids_raw  <- toupper(trimws(orig$case_id))
n_noid   <- sum(ids_raw == "")
uniq     <- unique(ids_raw[ids_raw != ""])
n_dup    <- sum(ids_raw != "") - length(uniq)
n_lines  <- length(readLines(spec$data$raw_path, warn = FALSE)) - 1L
removed  <- ledger[ledger$field == "record", ]
V$check("raw_rows_reconciled",
        nrow(raw) == n_lines && nrow(clean) + n_dup + n_noid == nrow(raw) &&
          sum(removed$rule == "duplicate_removed") == n_dup &&
          sum(removed$rule == "excluded_missing_case_id") == n_noid,
        sprintf("raw %d (file lines %d) = clean %d + duplicates %d + no id %d; ledger removals %d",
                nrow(raw), n_lines, nrow(clean), n_dup, n_noid, nrow(removed)))
V$check("case_ids_match_raw", !anyDuplicated(clean$case_id) && setequal(clean$case_id, uniq),
        sprintf("%d clean ids vs %d unique raw ids", length(unique(clean$case_id)), length(uniq)))

# value domains
lo <- as.Date(ref$plausible_onset_min); hi <- as.Date(spec$data$cutoff_date)
V$safe("onset_in_range", {
  on <- as.Date(clean$date_onset[clean$date_onset != ""], format = "%Y-%m-%d")
  rp <- as.Date(clean$date_report[clean$date_report != ""], format = "%Y-%m-%d")
  # at least one known outcome date: an onset date, or (v0.9, question counted by report date) a report date
  by_report <- identical(V$spec$question$outcome$date_basis, "report")
  (length(on) > 0 || (by_report && length(rp) > 0)) && !anyNA(on) && all(on >= lo & on <= hi) && !anyNA(rp) && all(rp >= lo & rp <= hi)
}, "dates ISO and in range; some case has a known outcome date")
V$safe("codes_standard", {
  age <- suppressWarnings(as.numeric(clean$age_years[clean$age_years != ""]))
  all(clean$sex %in% names(ref$sex_codes)) &&
    all(clean$district %in% c(unlist(ref$districts), "unknown")) &&
    !anyNA(age) && all(age >= 0 & age <= ref$age_max)
})

# every value that differs from the raw string must be in the ledger with that result
first_row <- match(clean$case_id, ids_raw)              # first raw occurrence = the kept record
missing_entries <- 0L; wrong_to <- 0L
for (f in fields) {
  changed <- which(clean[[f]] != orig[[f]][first_row])
  if (!length(changed)) next
  key_clean <- paste(clean$case_id[changed], f)
  led_f <- ledger[ledger$field == f, ]
  hit <- match(key_clean, paste(led_f$case_id, led_f$field))
  missing_entries <- missing_entries + sum(is.na(hit))
  wrong_to <- wrong_to + sum(!is.na(hit) & led_f$to[hit] != clean[[f]][changed])
}
V$check("ledger_covers_changes", missing_entries == 0 && wrong_to == 0,
        sprintf("%d changed values without ledger entry, %d ledger entries with a different result",
                missing_entries, wrong_to))
V$finish()
