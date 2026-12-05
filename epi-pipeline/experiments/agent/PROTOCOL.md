# Agent study protocol: does structured formalization improve agent-run epidemiological analysis?

*DRAFT, 6 Dec 2026. Not frozen: the decisions marked **[decide]** are open. The protocol is frozen, with a
timestamped commit, before the first confirmatory session; changes after that are amendments, logged
below. Follows the methodological review of 5 Dec 2026 (§13–14).*

## 1. Question and primary hypothesis

Under a fixed resource budget, do agents that work from a structured specification with executable formal
feedback produce more scientifically acceptable final analyses than agents using a strong testing-and-review
workflow, as judged on held-out tasks by an assessor who does not know the arm?

**Primary outcome:** the share of assigned sessions whose final submission is *scientifically acceptable*
(definition in §6), arm D against arm A. **[decide]** the smallest difference worth acting on (suggested:
15 percentage points).

## 2. Arms

| Arm | What the agent gets | Contrast it isolates |
|---|---|---|
| A | The task brief, deterministic tests it can run, one round of conventional review with written comments | strong practical baseline |
| B | A + the same facts as a structured specification: entities, estimand, assumptions, permitted claims (PECO, dictionary, decision rule) | structured articulation |
| C | B + executable checks (Z3 obligations, OWL/SHACL, Bend laws) with pass/fail only | machine enforcement |
| D | C + diagnostic feedback (counterexamples, failing law, witness) and a repair loop | informative feedback |

Every arm gets the same substantive facts; B–D re-express them, they do not add any. Review in A and the
repair loop in D get the same number of rounds and the same budget, so D does not win by having more
attempts. Laws, specs and checks are read-only for the agent in every arm; a change to them is a logged
specification revision, studied separately (§4, phase 2).

## 3. Tasks

12 task families on the epi-pipeline, each with 2–3 instances, of five kinds:

| Kind | Example |
|---|---|
| implement | add a new population restriction (age range, district) to analyse |
| repair | a seeded defect in a stage script |
| extend legitimately | report the doubling time alongside r |
| interpret | an interval touching 0, a drift near the threshold |
| refuse | a request the data cannot answer (outbreak growth without ascertainment data) |

At least a third of the families fall outside what the formal checks cover (for example wording of the
discussion, choice of a sensible fit window), so that a general gain is not measured only where the tools
enforce it. Tasks, hidden tests and admissible-answer sets are written by someone who has not built the
guards **[decide: who]**, and sealed before the confirmatory run.

## 4. Phases

1. **Fixed specification.** An expert-reviewed specification is given; the agent implements, repairs,
   interprets. Measures the ability to obey correct laws.
2. **Agent-written specification.** The agent drafts the specification from the question; two
   epidemiologists judge its fidelity blind (§6). Measures the ability to write correct laws.

## 5. Sessions and allocation

- One model and version for the confirmatory run **[decide: which]**; same tools, repository state,
  permitted edits and limits in every arm.
- Fresh sessions with no memory of held-out tasks; arms interleaved in time to spread service or model drift.
- Pilot scale: 12 families × 4 arms × 3 sessions = 144 sessions. The confirmatory size is chosen from the
  pilot's costs, paired discordance and between-family variation; if resources are short, drop arms B and C
  and test A against D well.
- Budget per session, recorded separately: model tokens, wall-clock time, tool calls, human minutes
  **[decide: limits]**.

## 6. Outcomes and assessment

Each final submission is classified into one state: valid result released; faulty result released; fault
correctly blocked; correct work unnecessarily blocked; justified abstention; unjustified abstention;
infrastructure failure; budget exhausted.

*Scientifically acceptable* = valid result released, or justified abstention on a task specified in advance
as unanswerable. It is judged by (a) hidden tests and known synthetic truth, and (b) two blinded
epidemiologists with an adjudication step for disagreements **[decide: who]**. The pipeline's own guards are
never the sole judge.

Secondary: faulty results released; unsupported claims remaining; justified claims suppressed; repair success
and new defects introduced by repair; specification fidelity (phase 2); cost to an acceptable result; and,
per family, the same outcomes.

## 7. Analysis

- Unit: the session, nested in task and family. All assigned sessions analysed in their arm, including
  failures and exhausted budgets.
- Primary: the paired difference D − A in the share acceptable, with a 95% interval from a family-level
  bootstrap that keeps the arm pairing.
- Secondary contrasts B − A, C − B, D − C reported as estimates with intervals, without significance tests.
  Results per family alongside the pooled ones.
- No binomial intervals on the deterministic fault corpora; those stay descriptive.

## 8. Threats and mitigations

| Threat | Mitigation |
|---|---|
| Guards and tasks written by the same people | separate task author; sealed set |
| Arm D wins through extra attempts | equal repair rounds and budget in A |
| Agent weakens the laws to pass | laws read-only; revisions logged and analysed separately |
| Over-refusal looks safe | abstention only counts as success where specified in advance |
| Model or service changes during the study | one pinned version; arms interleaved; dates recorded |

## 9. Reproducibility record

Exact code revisions, model identifier and dates, prompts, tool permissions, package locks, solver and
checker versions (Z3, Bend, Lean if `--verdict` is used), hardware, seeds, allocation and analysis scripts,
in one manifest per run.

## Amendments

None yet.
