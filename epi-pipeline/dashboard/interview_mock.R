# A scripted stand-in for Claude in the question conversation, for testing the dashboard
# (EPI_INTERVIEW_ENGINE=mock). Reads the same JSON on standard input and answers in the same form
# as `claude -p --output-format json --json-schema ...`. It follows a fixed script by turn number.
suppressPackageStartupMessages(library(jsonlite))
inp <- fromJSON(paste(readLines(file("stdin"), warn = FALSE), collapse = "\n"), simplifyVector = FALSE)
card <- inp$card_so_far
said <- Filter(function(t) t$from == "person", inp$conversation)
n <- length(said); last <- said[[n]]$text
stage <- "interviewing"; readback <- ""; open <- list()
if (n == 1) {
  card$purpose <- last; card$title <- "Is the outbreak growing, and how fast?"; card$disease <- "Simulated respiratory pathogen"
  reply <- "Thank you. Which recorded cases should count: all districts, sexes and ages? (I'd suggest all, unless you want to focus.)"
  open <- list("who counts", "time frame", "hypothesis")
} else if (n == 2) {
  card$population_description <- "Unique recorded cases notified by the data cutoff, all districts, all sexes, all ages."
  card$districts <- list("all"); card$sex <- list("all"); card$age_range <- "all"
  card$question_text <- "Among recorded cases notified by the cutoff, by what factor did daily cases with a known onset change from one day to the next, and is that change distinguishable from none?"
  reply <- "Noted. What is the data cutoff date (the day the data were extracted, YYYY-MM-DD)? I'll let the fit window be chosen automatically."
  open <- list("time frame", "hypothesis")
} else if (n == 3) {
  m <- regmatches(last, regexpr("[0-9]{4}-[0-9]{2}-[0-9]{2}", last))
  card$cutoff_date <- if (length(m)) m else ""
  reply <- "Do you expect a particular answer, from sources other than these data? For example: cases double at least every 14 days."
  open <- list("hypothesis")
} else {
  card$hypothesis$asked <- TRUE
  if (grepl("double", last, ignore.case = TRUE)) {
    card$hypothesis$present <- TRUE; card$hypothesis$statement <- "Recorded cases double at least every 14 days."
    card$hypothesis$rationale <- "Stated by the tester (mock)."; card$hypothesis$region_kind <- "at_least"; card$hypothesis$region_values <- list(0.0495)
  }
  stage <- "readback"
  readback <- paste0("**Your question:** ", card$title, "\n\n**Who counts:** ", card$population_description,
                     "\n\n**Over which period:** data up to ", card$cutoff_date, "; fit window chosen automatically.",
                     "\n\n**Your expectation:** ", if (isTRUE(card$hypothesis$present)) "cases double at least every 14 days (r ≥ 0.0495 per day)." else "none: the analysis describes, it does not test.",
                     "\n\n**What it cannot tell you:** whether true infections grew; that needs stable testing and reporting.\n\nIs this what you mean?")
  reply <- "Here is what I understood. Please read it once."
}
cat(toJSON(list(type = "result", is_error = FALSE, result = "",
                structured_output = list(reply = reply, stage = stage, readback = readback, open_points = open, card = card)),
           auto_unbox = TRUE, null = "null"))
