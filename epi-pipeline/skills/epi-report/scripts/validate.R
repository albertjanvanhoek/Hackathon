#!/usr/bin/env Rscript
# Validator for epi-report: the verdict follows from the estimates, the headline matches the
# verdict, every number is bound to its parameter, caveats are present, no case ids leak.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("report")
res  <- jsonlite::fromJSON(V$path("05_report", "results.json"))
md   <- readLines(V$path("05_report", "report.md"))
txt  <- paste(md, collapse = "\n")
est  <- V$read("03_model/estimates.csv")
mrep <- jsonlite::fromJSON(V$path("03_model", "model_report.json"))
r <- est[est$parameter == "growth_rate", ]
f2 <- function(x) ifelse(is.finite(x), formatC(x, format = "f", digits = 2), "infinite")
f3 <- function(x) ifelse(is.finite(x), formatC(x, format = "f", digits = 3), "Inf")

# drift flag: the protocol's rule for the SPEC's outcome handling (v0.9), applied to the model's
# diagnostics (which the model validator recomputed): completeness counts when cases without onset
# date are left out of an onset count; the delay counts for report-date counts, imputation, nowcast
o <- V$spec$question$outcome
uses_completeness <- !identical(o$date_basis, "report") && !identical(o$missing_onset, "impute")
uses_delay <- identical(o$date_basis, "report") || identical(o$missing_onset, "impute") || identical(o$recent_days, "nowcast")
exp_drift <- (uses_completeness && isTRUE(mrep$completeness_trend$drift)) || (uses_delay && isTRUE(mrep$delay_trend$drift))
Q0 <- jsonlite::fromJSON(V$path("00_protocol", "question.json"), simplifyVector = FALSE)
subject <- Q0$outcome$operational$subject %||% "recorded cases with a known onset date"

# verdict: recomputed independently from estimates and the drift rule
exp_verdict <- if (exp_drift) "uncertain_observation" else
  if (r$lower > 0) "growing" else if (r$upper < 0) "declining" else "uncertain"
V$check("verdict_recomputed", identical(res$verdict, exp_verdict), sprintf("%s vs expected %s", res$verdict, exp_verdict))

# headline: exactly one key-finding line, equal to results.json, wording consistent with the verdict
V$safe("headline_matches_verdict", {
  k <- match("## Key finding", md); line <- md[k + 2]
  du <- est[est$parameter %in% c("doubling_time", "halving_time"), ]
  pct <- formatC(100 * abs(exp(r$estimate) - 1), format = "f", digits = 1)
  words_ok <- switch(exp_verdict,
    growing = grepl("increasing", line) && !grepl("decreasing|uncertain", line) &&
      grepl(paste0(pct, "%"), line, fixed = TRUE) && grepl(f2(du$estimate), line, fixed = TRUE),
    declining = grepl("decreasing", line) && !grepl("increasing|uncertain", line) &&
      grepl(paste0(pct, "%"), line, fixed = TRUE) && grepl(f2(du$estimate), line, fixed = TRUE),
    uncertain = grepl("uncertain", line) && !grepl("increasing|decreasing", line),
    uncertain_observation = grepl("may reflect reporting", line) && !grepl("increasing|decreasing", line))
  identical(line, res$headline) && words_ok && grepl(tolower(subject), tolower(line), fixed = TRUE) && sum(md == res$headline) == 1 &&
    !grepl("outbreak is (growing|declining)", txt, ignore.case = TRUE)
})

# numbers: results.json estimates equal the model output; the estimates table row by row;
# any "R = x" elsewhere in the text must be one of the R values
V$safe("numbers_bound_to_estimates", {
  e <- res$estimates
  same <- identical(e$parameter, est$parameter) &&
    all(abs(e$estimate - est$estimate) < 1e-9 | (is.infinite(e$estimate) & is.infinite(est$estimate)))
  rows <- vapply(seq_len(nrow(est)), function(i) {
    expect <- sprintf("| %s | %s | %s to %s |", est$parameter[i], f3(est$estimate[i]), f3(est$lower[i]), f3(est$upper[i]))
    sum(startsWith(md, expect)) == 1 && sum(startsWith(md, paste0("| ", est$parameter[i], " |"))) == 1
  }, TRUE)
  Rv <- f2(unlist(est[est$parameter == "R", c("estimate", "lower", "upper")]))
  stated <- regmatches(txt, gregexpr("\\bR\\s*=\\s*-?[0-9.]+", txt))[[1]]
  stated <- sub("^R\\s*=\\s*", "", stated)
  same && all(rows) && all(stated %in% c(Rv, f3(unlist(est[est$parameter == "R", c("estimate", "lower", "upper")]))))
})

V$check("caveats_present", all(vapply(c(mrep$warnings, mrep$assumptions), function(w) grepl(w, txt, fixed = TRUE), TRUE)),
        paste(length(mrep$warnings), "warnings,", length(mrep$assumptions), "assumptions"))

imgs <- sub("^!\\[[^]]*\\]\\(([^)]+)\\)$", "\\1", grep("^!\\[[^]]*\\]\\([^)]+\\.png\\)$", md, value = TRUE))
V$check("figures_resolve", length(imgs) == 2 && all(file.exists(file.path(V$dir, imgs))), paste(imgs, collapse = ", "))

# privacy: literal token comparison (no regex built from identifiers). Purely numeric ids
# cannot be told apart from aggregate numbers and are skipped; that limit is reported.
ids <- read.csv(V$path("01_clean", "clean.csv"), colClasses = "character", na.strings = character(0))$case_id
tokens <- unique(unlist(strsplit(paste(c(md, if (file.exists(V$path("05_report", "report.html")))
  readLines(V$path("05_report", "report.html"), warn = FALSE)), collapse = " "), "[^A-Za-z0-9_.-]+")))
checkable <- ids[grepl("[A-Za-z]", ids)]
leaked <- intersect(checkable, tokens)
V$check("no_case_ids", !length(leaked),
        sprintf("%d ids checked, %d numeric-only ids not checkable, %d found%s", length(checkable),
                length(ids) - length(checkable), length(leaked),
                if (length(leaked)) paste0(": ", paste(head(leaked, 3), collapse = ", ")) else ""))

# research question: stated exactly as fixed in the protocol
Q <- jsonlite::fromJSON(V$path("00_protocol", "question.json"), simplifyVector = FALSE)
V$safe("question_stated", {
  rq <- res$research_question
  identical(rq$text, Q$text) && identical(rq$population, Q$population$description) &&
    identical(rq$exposure, Q$exposure$description) && identical(rq$comparator, Q$comparator$description) &&
    identical(rq$outcome, Q$outcome$description) && identical(rq$effect_measure, Q$effect_measure$id) &&
    md[match("## Research question", md) + 2] == Q$text &&
    all(vapply(c(Q$population$description, Q$exposure$description, Q$comparator$description, Q$outcome$description),
               function(x) grepl(x, txt, fixed = TRUE), TRUE))
}, "question text and PECO descriptions equal 00_protocol/question.json")

# formal summary: read the Z3 results independently and compare with the table in the report
V$safe("formal_summary_matches", {
  mf <- jsonlite::fromJSON(V$path("manifest.json"), simplifyVector = FALSE)
  if (identical(mf$components$z3, FALSE)) {
    any(grepl("Not run: Z3 was disabled", md, fixed = TRUE)) && !any(grepl("all discharged", md, fixed = TRUE))
  } else {
  sets <- c("spec", "learning", "protocol", "clean", "analyse", "model", "visualise")
  rows <- vapply(sets, function(s) {
    f <- jsonlite::fromJSON(V$path("formal", paste0(s, ".json")), simplifyVector = FALSE)
    kinds <- vapply(f$obligations, `[[`, "", "kind")
    ok <- isTRUE(f$passed) && all(vapply(f$obligations, function(o) identical(o$got, o$expect), TRUE))
    sprintf("| %s | %d | %d | %s |", s, length(f$obligations), sum(kinds == "theorem"), if (ok) "all discharged" else "FAILED")
  }, "")
  all(rows %in% md) && !any(grepl("| FAILED |", md, fixed = TRUE))
  }
}, "one row per formal set, recomputed from formal/<set>.json")

# hypothesis versus observation: outcome recomputed by evaluating region membership at the interval's
# endpoints and at every region boundary inside it (membership is constant between breakpoints)
V$safe("hypothesis_assessed", {
  H <- Q$hypothesis; h <- res$hypothesis
  if (!isTRUE(H$present)) identical(h$present, FALSE) && identical(h$outcome, "none") &&
    any(md == "No hypothesis was stated before the data; this analysis is descriptive.") && !any(startsWith(md, "**Outcome:**")) else {
    a <- H$region$a; b <- H$region$b; lo <- r$lower; hi <- r$upper
    member <- function(x) switch(H$region$kind, at_least = x >= a, at_most = x <= a, between = x >= a & x <= b, outside = x < a | x > b)
    eps <- 1e-9 * max(1, abs(c(a, b, lo, hi)))
    pts <- c(lo, hi, c(a, b, a - eps, a + eps, b - eps, b + eps)[c(a, b, a - eps, a + eps, b - eps, b + eps) >= lo &
                                                                 c(a, b, a - eps, a + eps, b - eps, b + eps) <= hi])
    exp_outcome <- if (exp_drift) "not_assessable" else
      if (all(member(pts))) "supported" else if (!any(member(pts))) "contradicted" else "inconclusive"
    words <- c(supported = "^\\*\\*Outcome:\\*\\* Supported:", contradicted = "^\\*\\*Outcome:\\*\\* Contradicted:",
               inconclusive = "^\\*\\*Outcome:\\*\\* Inconclusive:", not_assessable = "^\\*\\*Outcome:\\*\\* Not assessable:")
    out_lines <- md[startsWith(md, "**Outcome:**")]
    identical(h$outcome, exp_outcome) && identical(h$id, H$id) && identical(as.integer(h$version), as.integer(H$version)) &&
      length(out_lines) == 1 && grepl(words[[exp_outcome]], out_lines) &&
      any(md == sprintf("Stated before the data (%s, version %d): %s", H$id, as.integer(H$version), H$statement)) &&
      any(md == sprintf("Observed: r = %s per day (95%% CI %s to %s).", f3(r$estimate), f3(lo), f3(hi)))
  }
}, "hypothesis outcome recomputed from the interval, the region and the drift flag; wording and numbers in the report")

if (file.exists(V$path("05_report", "report.html")))
  V$check("html_consistent", file.size(V$path("05_report", "report.html")) > 1000 &&
            grepl(substr(res$headline, 1, 40), paste(readLines(V$path("05_report", "report.html"), warn = FALSE), collapse = " "), fixed = TRUE))
V$finish()
