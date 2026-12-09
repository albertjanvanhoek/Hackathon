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
| **Approve a checkpoint** (`framework/approve.R` in a terminal, or the dashboard's Approve button with the session PIN) | ❌ | ✅ only |
| Diagnose a failed validator; fix the spec | ✅ | |
| Change a stage's `run.R` / `SKILL.md` (improvement mode, on a branch) | ✅ | ✅ reviews the PR |
| Draft the `question:` (PECO) and `fair:` blocks of a spec | ✅ drafts | ✅ confirms; approves the question at the `protocol` checkpoint |
| Decide the licence, creators and whether row-level data go into the RO-Crate | | ✅ only |
| Change validators, `contracts.yaml`, `dictionary.yaml`, `requirements.yaml`, `framework/` (incl. `framework/formal/`), `tests/`, evaluation truth | ❌ | ✅ team decision |
| **Promote an evaluation baseline** (`evals/score.R --promote`) | ❌ | ✅ only |
| Present results | ✅ quotes `results.json` / `report.md` | ✅ |

## Allowed commands for agents

```
Rscript run_pipeline.R <spec.yaml>            Rscript run_pipeline.R --resume <run_dir>
Rscript evals/simulate.R                      Rscript evals/score.R [--label="…"]
Rscript evals/calibration.R [--reps=N]        Rscript tests/run_adversarial.R [probe ids]
Rscript framework/lint_skills.R               Rscript framework/check_requirements.R
z3 <run_dir>/formal/<set>.smt2  (re-check)    read-only tools on any file
```

`run_pipeline.R --eval` is refused by the harness for specs outside `evals/cases/` and `tests/`.

## Never (for agents)

- write to `data/raw/`, any run folder (`outputs/`), `evals/cases/`, `evals/baseline.json`,
  `framework/` (including the Z3 theory and fact extraction in `framework/formal/`),
  `contracts.yaml`, `dictionary.yaml`, `requirements.yaml`, `run_pipeline.R`, `*/scripts/validate.R`, `tests/`
- run `framework/approve.R` or `evals/score.R --promote`
- choose or type a dashboard approval PIN, press the dashboard's Approve button, or call
  `approve_with_pin()` / `approval_write()` from `framework/approval.R`
- change file permissions (`chmod`)
- write free-form conclusions that are not in `results.json`
- publish or deposit an RO-Crate (`06_package/crate/`) — that is a human decision

## Layers of protection, and what each one actually guarantees

| Layer | Prevents or detects | Holds against |
|---|---|---|
| 1. Harness deny rules (permissions) | prevents listed tool calls | ordinary agent mistakes; depends on the harness |
| 2. Hook `guardrails/protect_paths.py` | prevents calls that *look* like writes to protected paths | mistakes; **bypassable** (it matches text, it cannot resolve what a command touches) |
| 3. Harness integrity checks | **detects** any change to input snapshots, pipeline code or validated outputs, after every stage and before every exit | everything that leaves a trace by the next check; it cannot undo a change |
| 4. Approval binding | approvals are bound to hashes of inputs, spec, code, reviewed outputs and their Z3 results; resume refuses on mismatch | changed artifacts after review |
| 5. Human confirmation: the terminal in `approve.R`, or the PIN in the dashboard | `approve.R` needs `/dev/tty` (the console on Windows), which agent shells normally lack; the dashboard's Approve button needs the PIN the human typed in their own terminal when starting the dashboard (`dashboard/start.R`), kept only as a salted hash in that process's memory, locked after five wrong tries | casual misuse, including an agent that can drive the browser; **not authentication** (the name is not verified, and code running as the same user can write an approval record directly) |
| 6. OS-level read-only permissions | **prevents** writes | everything, if the agent runs as a user without write access |

**Visibility (not a protection layer).** The hook also records every tool call it sees in
`outputs/agent_activity.jsonl` (time, tool, target, allowed or blocked; never file contents), and the
run dashboard shows those calls next to the pipeline's events. It shows what happened; it prevents
nothing, and an agent that bypasses the hook also bypasses the record.

For real surveillance data, use layer 6: run the agent as a separate OS user (or in a
container) with read-only access to `data/raw/`, `framework/`, `contracts.yaml`,
`tests/`, the validators and `evals/`, and write access only to `specs/`, `outputs/` and
the stage `run.R` files on a branch. Human approval should then come from a different
account than the agent's.
