# LAWS.bend - what the decision logic of epi-pipeline must never break.
# Written by people; proven in PROOF.bend; checked with `bend PROOF.bend`.
# Each law restates a theorem or rule of framework/formal/theory/{core,protocol,peco}.smt2.
import Base
import ./core.bend as Core

# protocol.smt2 verdict_rule_partition, drift branch: a drift overrides any interval
law drift_overrides:
  for lo: Core.Z
  for hi: Core.Z
  {Core.verdict_of(True{}, lo, hi) == Core.UncertainObservation{} : Core.Verdict}

# ... growing exactly when the lower bound is above 0 (no drift)
law growing_iff_lower_positive:
  for +lo: Core.Z
  for hi: Core.Z
  {Core.Verdict.is_growing(Core.verdict_of(False{}, lo, hi)) == Core.Z.is_pos(lo) : Bool}

# ... declining exactly when the upper bound is below 0 and the lower bound is not above 0
law declining_iff_upper_negative:
  for lo: Core.Z
  for +hi: Core.Z
  {Core.Verdict.is_declining(Core.verdict_of(False{}, lo, hi)) == Bool.and(Bool.not(Core.Z.is_pos(lo)), Core.Z.is_neg(hi)) : Bool}

# ... uncertain exactly when the interval includes 0
law uncertain_iff_interval_includes_zero:
  for +lo: Core.Z
  for +hi: Core.Z
  {Core.Verdict.is_uncertain(Core.verdict_of(False{}, lo, hi)) == Bool.and(Bool.not(Core.Z.is_pos(lo)), Bool.not(Core.Z.is_neg(hi))) : Bool}

# protocol.smt2 outbreak_claim_requires_untestable_assumption
law outbreak_up_needs_ascertainment:
  for v: Core.Verdict
  {Core.licensed(Core.ClaimOutbreakUp{}, v, False{}) == False{} : Bool}

law outbreak_down_needs_ascertainment:
  for v: Core.Verdict
  {Core.licensed(Core.ClaimOutbreakDown{}, v, False{}) == False{} : Bool}

# protocol.smt2 verdict_licenses_one_primary_claim
law one_primary_claim:
  for +v: Core.Verdict
  {Nat.add(Core.count(Core.licensed(Core.ClaimUp{}, v, False{})), Nat.add(Core.count(Core.licensed(Core.ClaimDown{}, v, False{})), Nat.add(Core.count(Core.licensed(Core.ClaimUnsure{}, v, False{})), Core.count(Core.licensed(Core.ClaimReporting{}, v, False{}))))) == 1n : Nat}

# core.smt2 monday: weeks start on Monday, so the first week runs to the next Sunday
law first_week_ends_on_sunday:
  for +d: Core.Weekday
  {Nat.add(Core.first_week_days(d), Core.Weekday.index(d)) == 7n : Nat}

# peco.smt2 pop_age: with an age range, unknown age is outside the population
law unknown_age_outside_range:
  for lo: Nat
  for hi: Nat
  {Core.in_age(Core.Range{lo, hi}, Core.Unknown{}) == False{} : Bool}

# ... without one, every case is inside
law all_ages_include_everyone:
  for age: Core.Age
  {Core.in_age(Core.AllAges{}, age) == True{} : Bool}

# ... both bounds of a range are inclusive
law range_bounds_inclusive:
  for +a: Nat
  {Core.in_age(Core.Range{a, a}, Core.Known{a}) == True{} : Bool}
