---
name: epi-report
description: Assemble an outbreak analysis run into a short report (key finding, estimates, figures, cleaning summary, validation, provenance, limitations) as Markdown and HTML. Use as stage 5 of epi-pipeline.
---

# epi-report

**Run:** `Rscript skills/epi-report/scripts/run.R <spec.yaml> <run_dir>`
**Validate:** `Rscript skills/epi-report/scripts/validate.R <spec.yaml> <run_dir>`
**Reads** the whole run folder. **Writes** `05_report/report.md` and `report.html`
(if pandoc is available).

## Rules

- Aggregates only. The validator fails if any case id appears in the report.
- Every number comes from a stage output; the validator checks that all estimates
  appear in the text. The plain-language verdict (growing / declining / uncertain)
  follows from the CI of r, not from wording choices.
- Always include provenance (spec and raw-data checksums, R version, who approved
  which checkpoint) and the limitations section.

## For the agent

When presenting the report, quote the key finding and the limitations as written.
Do not add interpretation that the report does not support.

## Upgrade path

Quarto template with organisation branding; a short version for decision makers;
translations. Keep the validator rules.
