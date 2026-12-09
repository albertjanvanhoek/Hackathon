#!/usr/bin/env Rscript
# epi-visualise: incidence + model -> 04_visualise/{epicurve.png, epicurve_data.csv, growth_fit.png, figures.json}
# Each figure is drawn from a data file that is written first, so the validator can check
# the plotted numbers against upstream data instead of trusting metadata.
suppressPackageStartupMessages({ library(yaml); library(jsonlite); library(ggplot2) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "04_visualise"); dir.create(out, recursive = TRUE, showWarnings = FALSE)

weekly <- read.csv(file.path(run_dir, "02_analyse", "incidence_weekly.csv"))
weekly$week_start <- as.Date(weekly$week_start)
mf <- read.csv(file.path(run_dir, "03_model", "model_fit.csv")); mf$date <- as.Date(mf$date)
mrep <- fromJSON(file.path(run_dir, "03_model", "model_report.json"))
`%||%` <- function(a, b) if (is.null(a)) b else a
Q <- fromJSON(file.path(run_dir, "00_protocol", "question.json"), simplifyVector = FALSE)
by_report <- identical(Q$outcome$operational$date_basis, "report")
date_word <- if (by_report) "report" else "symptom onset"
adjusted_any <- isTRUE((Q$outcome$operational$n_series %||% 1) > 1) || identical(Q$outcome$operational$recent_days, "nowcast")
cutoff <- as.Date(spec$data$cutoff_date)
trunc_start <- cutoff - spec$model$right_truncation_days + 1

theme_set(theme_minimal(base_size = 12) +
          theme(panel.grid.minor = element_blank(), plot.title.position = "plot"))
bar_col <- "#2C6E91"; fit_col <- "#C0502E"; grey <- "grey55"

weekly$status <- ifelse(weekly$week_start + 6 >= trunc_start, "incomplete (reporting delay)", "complete")
write.csv(transform(weekly, week_start = format(week_start)), file.path(out, "epicurve_data.csv"), row.names = FALSE)
weekly <- read.csv(file.path(out, "epicurve_data.csv")); weekly$week_start <- as.Date(weekly$week_start)
p1 <- ggplot(weekly, aes(week_start + 3, cases, fill = status)) +
  geom_col(width = 6.3) +
  scale_fill_manual(values = c(complete = bar_col, `incomplete (reporting delay)` = "#9DBFD3"), name = NULL) +
  scale_x_date(breaks = weekly$week_start + 3, labels = weekly$iso_week) +
  labs(title = sprintf("Recorded cases by week of %s (n = %d with %s date)", date_word, sum(weekly$cases), if (by_report) "report" else "onset"),
       subtitle = sprintf("%s, data to %s%s", spec$analysis$disease, format(cutoff),
                          if (adjusted_any) "; before imputation and nowcast (see the growth figure)" else ""),
       x = sprintf("ISO week of %s", if (by_report) "report" else "onset"), y = "Cases") +
  theme(axis.text.x = element_text(angle = 45, hjust = 1), legend.position = "bottom",
        panel.grid.major.x = element_blank())
ggsave(file.path(out, "epicurve.png"), p1, width = 8, height = 4.5, dpi = 150, bg = "white")

win <- as.Date(mrep$fit_window)
est <- read.csv(file.path(run_dir, "03_model", "estimates.csv"))
r <- est[est$parameter == "growth_rate", ]; R <- est[est$parameter == "R", ]
p2 <- ggplot(mf, aes(date)) +
  annotate("rect", xmin = win[1], xmax = win[2], ymin = 0, ymax = Inf, fill = bar_col, alpha = 0.06) +
  geom_ribbon(aes(ymin = lower, ymax = upper), fill = fit_col, alpha = 0.2) +
  geom_point(aes(y = observed, shape = in_window), colour = "grey20", size = 1.6) +
  (if (adjusted_any) geom_point(aes(y = adjusted), colour = fit_col, size = 1.1, alpha = 0.8) else NULL) +
  geom_line(aes(y = fitted), colour = fit_col, linewidth = 0.9) +
  scale_shape_manual(values = c(`TRUE` = 16, `FALSE` = 1),
                     labels = c(`TRUE` = "used in fit", `FALSE` = "excluded (truncated)"), name = NULL) +
  labs(title = if (adjusted_any) "Daily cases (grey: known onset; red: imputed and/or nowcast) with fitted exponential growth" else
         "Daily cases with fitted exponential growth",
       subtitle = sprintf("r = %.3f/day (95%% CI %.3f to %.3f), R = %.2f (%.2f to %.2f)",
                          r$estimate, r$lower, r$upper, R$estimate, R$lower, R$upper),
       x = sprintf("Date of %s", date_word), y = "Cases per day") +
  theme(legend.position = "bottom")
ggsave(file.path(out, "growth_fit.png"), p2, width = 8, height = 4.5, dpi = 150, bg = "white")

write_json(list(
  list(file = "epicurve.png", title = "Cases by week of symptom onset",
       source = "04_visualise/epicurve_data.csv", total_plotted = sum(weekly$cases)),
  list(file = "growth_fit.png", title = "Daily cases with fitted exponential growth",
       source = "03_model/model_fit.csv", total_plotted = sum(mf$observed))),
  file.path(out, "figures.json"), auto_unbox = TRUE, pretty = TRUE)
cat("visualise: 2 figures written\n")
