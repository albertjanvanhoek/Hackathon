---
name: epi-visualise
description: Draw a weekly epicurve with incomplete recent weeks marked and a growth-fit plot (observed daily counts, fitted curve, fit window) in R with ggplot2. Use as stage 4 of epi-pipeline or when an epicurve is needed.
---

# epi-visualise

**Run:** `Rscript skills/epi-visualise/scripts/run.R <spec.yaml> <run_dir>`
**Validate:** `Rscript skills/epi-visualise/scripts/validate.R <spec.yaml> <run_dir>`
**Reads** `02_analyse/*`, `03_model/*`. **Writes** `04_visualise/epicurve.png`,
`growth_fit.png`, `figures.json`.

## Conventions

- Epicurve by **onset** date in ISO weeks; weeks affected by reporting delay are shown
  in a lighter colour with a legend, never left unmarked.
- Title states n; subtitle states pathogen and data cutoff.
- Growth plot: points used in the fit are filled, truncated ones open; the subtitle
  carries the estimates exactly as in `estimates.csv`.
- `figures.json` records what each figure plots; the validator checks that every
  figure shows all cases with onset. A figure that disagrees with the data fails.

## Upgrade path

Epicurve stratified by district or age band; maps. Add figures, register them in
`figures.json`, keep the existing two.
