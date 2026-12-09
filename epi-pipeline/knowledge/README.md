# knowledge/ — what the pipeline has learned

`ledger.jsonl` is created by the first completed analysis whose spec states a hypothesis. One JSON
object per line, appended by `framework/learn.R record` at the end of a run and never edited:
the run, the hypothesis (id, version, statement, region, what it revises, the runs it accounts for),
the estimate and its interval, the drift flag, the outcome (supported, contradicted, inconclusive,
not_assessable), md5 sums of the run's question, results and ledger snapshot, and a sha256 hash
chained to the previous line. An edited or reordered line breaks the chain and blocks the next run.

    Rscript framework/learn.R status            # writes THEORY.md and theory.smt2 here; Z3 re-checks them

Evaluation runs never write here (the harness refuses `--eval` with this ledger); probes and
experiments use `--ledger=runs/<name>.jsonl`. This folder is protected for agents
(`framework/guardrails/protect_paths.py`): what was learned is recorded by the harness, not written by hand.
See `docs/ARCHITECTURE.md` §11.
