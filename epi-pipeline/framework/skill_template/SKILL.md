---
name: epi-<stage>
description: <One sentence: what the stage does and when an agent should use it.>
stage: <stage name as in contracts.yaml>
---

# epi-<stage>

**Run:** `Rscript skills/epi-<stage>/scripts/run.R <spec.yaml> <run_dir>` (normally called by the harness)

## Purpose
<What problem this stage solves, in two or three sentences.>

## Claims this output supports
<The estimand or exact meaning of each output. Then: "It must not be used to claim …".>

## Inputs and outputs
See `contracts.yaml` → `<stage>`. <Only add what the contract cannot express.>

## Method
<Steps, in order. Name packages and versions if used.>

## Assumptions
- <assumption> (checked by: <diagnostic> | not testable here)

## Validator
Recomputes from <upstream files>. Required checks:
- `<check_id>`: <what is recomputed and compared>

## Failure probes
- `<probe_id>`: <how the probe breaks the stage>

## Decisions
- Agent may: <…>
- Human decides: <…>

## Upgrade path
<Better methods/packages; which outputs are added, which contract parts stay.>
