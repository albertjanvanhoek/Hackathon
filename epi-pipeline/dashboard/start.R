#!/usr/bin/env Rscript
# Start the dashboard. Run from the epi-pipeline/ folder:
#
#   Rscript dashboard/start.R [port]        default port 8787 -> http://127.0.0.1:8787
#
# Needs: shiny, bslib, DT, commonmark, processx (install.packages(c("shiny","bslib","DT","commonmark","processx"))).
if (!file.exists("run_pipeline.R")) stop("run this from the epi-pipeline/ folder: Rscript dashboard/start.R")
args <- commandArgs(trailingOnly = TRUE)
port <- if (length(args)) as.integer(args[1]) else 8787L
Sys.setenv(EPI_ROOT = normalizePath(".", winslash = "/"))
options(shiny.autoreload = TRUE)   # edits to the dashboard code reload the page
shiny::runApp("dashboard", port = port, host = "127.0.0.1", launch.browser = FALSE)
