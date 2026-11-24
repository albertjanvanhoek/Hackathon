#!/usr/bin/env Rscript
# Validator for epi-visualise: images are real PNGs and the plotted data match upstream data.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("visualise")
figs <- jsonlite::fromJSON(V$path("04_visualise", "figures.json"))

png_info <- function(p) {               # signature + IHDR width/height, base R only
  if (!file.exists(p)) return(NULL)
  b <- readBin(p, "raw", n = 33)
  if (length(b) < 33 || !identical(b[1:8], as.raw(c(0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a))) ||
      rawToChar(b[13:16]) != "IHDR") return(NULL)
  int <- function(x) sum(as.integer(x) * 256^(3:0))
  list(width = int(b[17:20]), height = int(b[21:24]))
}
info <- lapply(file.path(V$dir, c("epicurve.png", "growth_fit.png")), png_info)
V$check("png_valid", all(vapply(info, function(i) !is.null(i) && i$width >= 600 && i$height >= 300, TRUE)) &&
          all(c("epicurve.png", "growth_fit.png") %in% figs$file),
        paste(vapply(info, function(i) if (is.null(i)) "invalid" else paste0(i$width, "x", i$height), ""), collapse = ", "))

V$safe("plotted_data_recomputed", {
  ed <- V$read("04_visualise/epicurve_data.csv", colClasses = c("character", "character", "numeric", "character"))
  wk <- V$read("02_analyse/incidence_weekly.csv", colClasses = c("character", "character", "numeric"))
  mf <- V$read("03_model/model_fit.csv"); daily <- V$read("02_analyse/incidence_daily.csv")
  trunc_start <- as.Date(V$spec$data$cutoff_date) - V$spec$model$right_truncation_days + 1
  exp_status <- ifelse(as.Date(wk$week_start) + 6 >= trunc_start, "incomplete (reporting delay)", "complete")
  identical(ed$week_start, wk$week_start) && identical(ed$cases, wk$cases) && identical(ed$status, exp_status) &&
    identical(as.numeric(mf$observed), as.numeric(daily$cases))
}, "epicurve_data.csv vs incidence_weekly.csv; growth plot data vs incidence_daily.csv")

n_onset <- sum(V$read("02_analyse/incidence_daily.csv")$cases)
V$check("all_cases_plotted", all(figs$total_plotted == n_onset), paste(figs$total_plotted, collapse = ", "))
V$finish()
