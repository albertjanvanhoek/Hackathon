#!/usr/bin/env Rscript
# epi-<stage>: <inputs> -> <stage_dir>/{<outputs>}
# Rules: read only declared inputs; write only the stage folder; deterministic;
# stop() on configuration you do not implement; log every transformation.
suppressPackageStartupMessages({ library(yaml); library(jsonlite) })
args <- commandArgs(trailingOnly = TRUE)
spec <- read_yaml(args[1]); run_dir <- args[2]
out <- file.path(run_dir, "<stage_dir>"); dir.create(out, recursive = TRUE, showWarnings = FALSE)

# ... compute ...
# write.csv(result, file.path(out, "<output>.csv"), row.names = FALSE)
