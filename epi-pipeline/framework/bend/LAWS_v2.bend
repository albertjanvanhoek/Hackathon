# LAWS_v2.bend - strengthened laws (v0.7), after a methodological review showed that LAWS.bend admits
# task-invalid implementations. Changes from LAWS.bend:
#   - laws use the independent predicates of spec.bend, never core.bend's own helpers;
#   - the verdict laws hold on the operational domain (intervals with lo <= hi), not on impossible inputs;
#   - every claim is tied to the verdict that licenses it, for both values of the ascertainment flag
#     (LAWS.bend only counted one primary claim per verdict);
#   - age membership is stated for every range, not only for ranges of a single age;
#   - witness laws require each verdict to occur (non-vacuity).
# Proven in PROOF_v2.bend; checked with `bend PROOF_v2.bend`.
import Base
import ./core.bend as Core
import ./spec.bend as S

# ---- verdict rule (protocol.smt2 verdict_rule_partition) -------------------------------------------------
law drift_overrides:
  for lo: Core.Z
  for hi: Core.Z
  {Core.verdict_of(True{}, lo, hi) == Core.UncertainObservation{} : Core.Verdict}

# for lo <= hi: growing exactly when lo > 0
law growing_iff_lower_positive:
  for +lo: Core.Z
  for +hi: Core.Z
  {Bool.or(S.beq(S.growing(Core.verdict_of(False{}, lo, hi)), S.pos(lo)), Bool.not(S.le(lo, hi))) == True{} : Bool}

# for lo <= hi: declining exactly when hi < 0
law declining_iff_upper_negative:
  for +lo: Core.Z
  for +hi: Core.Z
  {Bool.or(S.beq(S.declining(Core.verdict_of(False{}, lo, hi)), S.neg(hi)), Bool.not(S.le(lo, hi))) == True{} : Bool}

# for lo <= hi: uncertain exactly when the interval includes 0
law uncertain_iff_interval_includes_zero:
  for +lo: Core.Z
  for +hi: Core.Z
  {Bool.or(S.beq(S.uncertain(Core.verdict_of(False{}, lo, hi)), Bool.and(Bool.not(S.pos(lo)), Bool.not(S.neg(hi)))), Bool.not(S.le(lo, hi))) == True{} : Bool}

# witnesses: every verdict occurs (the rule is not vacuously safe)
law witness_observation:
  {Core.verdict_of(True{}, Core.Pos{0n}, Core.Pos{1n}) == Core.UncertainObservation{} : Core.Verdict}

law witness_growing:
  {Core.verdict_of(False{}, Core.Pos{0n}, Core.Pos{1n}) == Core.Growing{} : Core.Verdict}

law witness_declining:
  {Core.verdict_of(False{}, Core.Neg{1n}, Core.Neg{0n}) == Core.Declining{} : Core.Verdict}

law witness_uncertain:
  {Core.verdict_of(False{}, Core.Neg{0n}, Core.Pos{0n}) == Core.Uncertain{} : Core.Verdict}

# ---- claims: each claim exactly when its verdict (and, for outbreak claims, the assumption) holds ----------
law up_iff_growing:
  for +v: Core.Verdict
  for asc: Bool
  {Core.licensed(Core.ClaimUp{}, v, asc) == S.growing(v) : Bool}

law down_iff_declining:
  for +v: Core.Verdict
  for asc: Bool
  {Core.licensed(Core.ClaimDown{}, v, asc) == S.declining(v) : Bool}

law unsure_iff_uncertain:
  for +v: Core.Verdict
  for asc: Bool
  {Core.licensed(Core.ClaimUnsure{}, v, asc) == S.uncertain(v) : Bool}

law reporting_iff_observation:
  for +v: Core.Verdict
  for asc: Bool
  {Core.licensed(Core.ClaimReporting{}, v, asc) == S.observation(v) : Bool}

law outbreak_up_iff_growing_and_ascertainment:
  for +v: Core.Verdict
  for +asc: Bool
  {Core.licensed(Core.ClaimOutbreakUp{}, v, asc) == Bool.and(S.growing(v), asc) : Bool}

law outbreak_down_iff_declining_and_ascertainment:
  for +v: Core.Verdict
  for +asc: Bool
  {Core.licensed(Core.ClaimOutbreakDown{}, v, asc) == Bool.and(S.declining(v), asc) : Bool}

# ---- ISO weeks (core.smt2 monday): the first week of a series ends on Sunday ----------------------------------
law first_week_ends_on_sunday:
  for +d: Core.Weekday
  {Nat.add(Core.first_week_days(d), S.idx(d)) == 7n : Nat}

# ---- population by age (peco.smt2 pop_age) --------------------------------------------------------------
law age_range_membership:
  for +lo: Nat
  for +hi: Nat
  for +a: Nat
  {Core.in_age(Core.Range{lo, hi}, Core.Known{a}) == S.in_range(lo, hi, a) : Bool}

law unknown_age_outside_range:
  for lo: Nat
  for hi: Nat
  {Core.in_age(Core.Range{lo, hi}, Core.Unknown{}) == False{} : Bool}

law all_ages_include_everyone:
  for age: Core.Age
  {Core.in_age(Core.AllAges{}, age) == True{} : Bool}
