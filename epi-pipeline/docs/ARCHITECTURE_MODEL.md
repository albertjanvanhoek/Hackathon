# Architecture model (v0.4)

Generated from `architecture.yaml` by `Rscript framework/check_architecture.R --render`. Do not edit by hand.

Model checked with Z3 (`framework/formal/theory/architecture.smt2`): well formed and consistent with the harness.

Stage gate (after every stage, in order): stage_run → contract_check → validator → z3 → semantic → integrity.

| component | layer | acts | toggle | guarantees | audits | status |
|---|---|---|---|---|---|---|
| **spec_schema**: Spec schema preflight | structure | preflight | – | Q1 | – | active |
| **input_snapshot**: Read-only input snapshot and manifest | integrity | preflight | – | F4, Z7 | – | active |
| **contract_check**: Structural contract check | structure | after_stage | `contract_check` | A2 | – | active |
| **validator**: Independent stage validator | statistics | after_stage | `validator` | A2, Q5, F9 | – | active |
| **z3**: Z3 proof obligations (preflight and every stage) | logic | preflight, after_stage | `z3` | Z2, Z3, Z4, Z5, Z6, Z7, Z8, Q5, Q6, F7, L1, L2 | validator, semantic | active |
| **semantic**: OWL 2 RL + SHACL checks (protocol and package) | semantics | after_stage | `semantic` | S1, S2, S3, S4, S5, S6, S7 | validator, z3 | active |
| **integrity**: Integrity check (hashes of inputs, code, outputs, formal and semantic results) | integrity | after_stage, resume, exit | `integrity` | Z8, S6, Q4 | – | active |
| **checkpoint**: Human checkpoints and hash-bound approvals | human | after_stage, resume | – | Q4 | – | active |
| **package_stage**: FAIR package (RO-Crate 1.2) | record | final_stage | – | F1, F2, F3, F4, F5, F6, F8 | validator, z3, semantic | active |
| **hook**: Tool-use guardrail hook (agent loop) | agent | agent_loop | – | A1 | – | active |
| **dashboard**: Live run dashboard and agent activity log | observability | every_event, agent_loop | – | V1, V2, V3 | – | active |
| **bend_core**: Proof-checked Bend 2 core of the decision logic (v0.6) | logic | on_code_change | – | B1, B4, B5 | – | active |
| **knowledge_ledger**: Knowledge ledger and hypothesis revision rules (v0.8) | record | preflight, exit | – | L3, L4, L5 | – | active |
| **lean**: Lean certification of the data-free theorems (core.smt2) | logic | on_theory_change | – | Z6 | – | planned |
| **sparql_cq**: SPARQL competency questions on the crate | semantics | final_stage | – | F5 | – | planned |
| **odrl**: ODRL policies for data access and reuse | policy | final_stage | – | F8 | – | planned |

What each component checks:

- **spec_schema** (reads spec.yaml, contracts.yaml): types, required fields and allowed values of the spec (Pydantic-like).
- **input_snapshot** (reads spec.yaml, raw data): inputs are copied read-only and hashed; code digest, git commit, package and solver versions recorded.
- **contract_check** (reads stage outputs, contracts.yaml): every contracted output exists, is non-empty, has exactly the contracted columns / is valid JSON.
- **validator** (reads stage outputs, upstream outputs, spec): recomputes the stage's results from upstream data (refits, recounts), nonce-bound validation.json.
- **z3** (reads facts extracted by framework/formal/facts.R from upstream artifacts): arithmetic and logic of the values; decision rule and claim licensing; crate completeness.
- **semantic** (reads knowledge graph built by framework/semantic/kg.py from question, dictionary, crate metadata, contracts, manifest): meaning, links, vocabulary and lineage of the metadata; consistency and non-vacuity.
- **integrity** (reads manifest.json, stages/*.json): nothing validated earlier has changed since.
- **checkpoint** (reads checkpoint hashes, approval records): a named person reviewed exactly these artifacts.
- **package_stage** (reads the whole run folder): (records) dataset, dictionary, materials, provenance, formal and semantic results.
- **hook** (reads tool calls of an agent): writes to protected paths and human-only commands are blocked (a speed bump, not a lock).
- **dashboard** (reads log.jsonl, manifest.json, run_status.json, validation, Z3 and semantic results, outputs/agent_activity.jsonl): nothing - it shows, for people, which stage and check are running, what passed or failed and why, and what the agent did (including blocked calls).
- **bend_core** (reads framework/bend/core.bend, framework/bend/spec.bend, framework/bend/LAWS_v2.bend, framework/bend/PROOF_v2.bend): the decision rule, claim licensing, ISO week start and age-range rule satisfy their laws (v0.7, stated with independent spec predicates, on the operational domain) for every input; an edit whose proof does not check is refused.
- **knowledge_ledger** (reads spec.yaml, knowledge/ledger.jsonl, 05_report/results.json): the ledger's hash chain is intact; a new version follows its predecessor, cites every earlier assessable run of its lineage, is contradicted by none of them, changes the claim and stays falsifiable; a completed run's outcome is appended.
- **lean** (reads framework/formal/theory/core.smt2): kernel-checked proofs of the decision-rule partition, claim licensing, duration and R lemmas.
- **sparql_cq** (reads crate knowledge graph): stated questions a reuser asks (e.g. which inputs does the verdict depend on) are answerable.
- **odrl** (reads spec fair block, crate): machine-readable licence, access conditions and purposes; withheld data consistent with policy.
