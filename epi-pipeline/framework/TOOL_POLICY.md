# Tool-use policy for agents (harness-agnostic)

Applies to any agent harness (Claude Code, Pi, Codex, a local-model loop) that drives this
pipeline. `guardrails/claude-code-settings.example.json` implements it for Claude Code;
other harnesses should implement the same allow/deny lists.

## Roles

| Decision | Agent | Human |
|---|---|---|
| Inspect raw data (read only) | ✅ | ✅ |
| Draft or adapt a spec | ✅ drafts | ✅ confirms before the run |
| Start a run, resume a run | ✅ | ✅ |
| Explain a checkpoint and summarise what to review | ✅ | |
| **Approve a checkpoint** (`framework/approve.R`) | ❌ | ✅ only |
| Diagnose a failed validator; fix the spec | ✅ | |
| Change a stage's `run.R` / `SKILL.md` (improvement mode, on a branch) | ✅ | ✅ reviews the PR |
| Change validators, `contracts.yaml`, `framework/`, `tests/`, evaluation truth | ❌ | ✅ team decision |
| **Promote an evaluation baseline** (`evals/score.R --promote`) | ❌ | ✅ only |
| Present results | ✅ quotes `results.json` / `report.md` | ✅ |

## Allowed commands for agents

```
Rscript run_pipeline.R <spec.yaml>            Rscript run_pipeline.R --resume <run_dir>
Rscript evals/simulate.R                      Rscript evals/score.R [--label="…"]
Rscript evals/calibration.R [--reps=N]        Rscript tests/run_adversarial.R [probe ids]
Rscript framework/lint_skills.R               read-only tools on any file
```

`run_pipeline.R --eval` is refused by the harness for specs outside `evals/cases/` and `tests/`.

## Never (for agents)

- write to `data/raw/`, any run folder (`outputs/`), `evals/cases/`, `evals/baseline.json`,
  `framework/`, `contracts.yaml`, `run_pipeline.R`, `*/scripts/validate.R`, `tests/`
- run `framework/approve.R` or `evals/score.R --promote`
- change file permissions (`chmod`)
- write free-form conclusions that are not in `results.json`

## Layers of protection, and what each one actually guarantees

| Layer | Prevents or detects | Holds against |
|---|---|---|
| 1. Harness deny rules (permissions) | prevents listed tool calls | ordinary agent mistakes; depends on the harness |
| 2. Hook `guardrails/protect_paths.py` | prevents calls that *look* like writes to protected paths | mistakes; **bypassable** (it matches text, it cannot resolve what a command touches) |
| 3. Harness integrity checks | **detects** any change to input snapshots, pipeline code or validated outputs, after every stage and before every exit | everything that leaves a trace by the next check; it cannot undo a change |
| 4. Approval binding | approvals are bound to hashes of inputs, spec, code and reviewed outputs; resume refuses on mismatch | changed artifacts after review |
| 5. Terminal confirmation in `approve.R` | needs `/dev/tty`, which agent shells normally lack | casual misuse; **not authentication** (the name is not verified) |
| 6. OS-level read-only permissions | **prevents** writes | everything, if the agent runs as a user without write access |

For real surveillance data, use layer 6: run the agent as a separate OS user (or in a
container) with read-only access to `data/raw/`, `framework/`, `contracts.yaml`,
`tests/`, the validators and `evals/`, and write access only to `specs/`, `outputs/` and
the stage `run.R` files on a branch. Human approval should then come from a different
account than the agent's.
