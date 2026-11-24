#!/usr/bin/env Rscript
# Validator for epi-<stage>. Recompute from upstream artifacts; never trust the stage's own counts.
source(file.path(Sys.getenv("EPI_ROOT", "."), "framework", "validator.R"))
V <- validator("<stage>")

# V$safe("<check_id>", { <independent recomputation> == <stage output> }, "<what was compared>")

V$finish()
