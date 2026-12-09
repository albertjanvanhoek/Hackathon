#!/usr/bin/env Rscript
# Start the dashboard. Run from the epi-pipeline/ folder:
#
#   Rscript dashboard/start.R [port]        default port 8787 -> http://127.0.0.1:8787
#
# At start it asks, in this terminal, for an approval PIN. With a PIN you can approve checkpoints
# with the dashboard's Approve button; without one (Enter, or no terminal) the dashboard shows the
# framework/approve.R command instead. The PIN is kept only in this process's memory.
#
# Needs: shiny, bslib, DT, commonmark, processx, digest (install.packages(c("shiny","bslib","DT","commonmark","processx","digest"))).
if (!file.exists("run_pipeline.R")) stop("run this from the epi-pipeline/ folder: Rscript dashboard/start.R")
args <- commandArgs(trailingOnly = TRUE)
port <- if (length(args)) as.integer(args[1]) else 8787L
Sys.setenv(EPI_ROOT = normalizePath(".", winslash = "/"))
local({ source("framework/lib.R", local = TRUE); source("framework/approval.R", local = TRUE); pin_from_terminal() })
options(shiny.autoreload = TRUE)   # edits to the dashboard code reload the page
shiny::runApp("dashboard", port = port, host = "127.0.0.1", launch.browser = FALSE)
