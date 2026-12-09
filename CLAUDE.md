# Hackathon: epi-pipeline (v0.8)

- Work from `epi-pipeline/`. Start with `epi-pipeline/skills/epi-pipeline/SKILL.md` (orchestrator:
  Mode 1 analyse a dataset, Mode 2 improve the pipeline, Mode 3 handle dashboard notes) and follow
  `epi-pipeline/framework/TOOL_POLICY.md`: never run `framework/approve.R` or `evals/score.R --promote`,
  never write to `data/raw/`, `outputs/`, `evals/cases/`, `knowledge/`, `framework/`, validators or `tests/`.
- A hypothesis in a spec is the human's, stated before the data: never derive one from the data.
- On this Windows machine R is not on PATH: use `"C:/Program Files/R/R-4.3.0/bin/Rscript.exe"`.
  Z3 comes from winget (Microsoft.Z3) and Python 3.13 (`python`, not `python3`) has rdflib, pyshacl,
  owlrl, pyyaml; `framework/lib.R` finds both.
- Dashboard: `Rscript dashboard/start.R` (from `epi-pipeline/`) → http://127.0.0.1:8787. Review notes:
  `Rscript dashboard/notes.R list`.
- Changes go on a branch; the human reviews the PR.
