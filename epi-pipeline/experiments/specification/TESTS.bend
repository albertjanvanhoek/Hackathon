# TESTS.bend - targeted unit tests of the decision logic (comparator arm "unit tests", v0.7).
# Expected values come from the requirements (protocol decision rule, claim licensing, ISO weeks, PECO
# population), not from the laws, and test each boundary once: interval bounds at 0, drift, both values of
# the ascertainment flag, Monday and Sunday starts, and an age range [3, 5] at lo - 1, lo, interior, hi,
# hi + 1, unknown age, a single-age range and a reversed range. Written 6 Dec 2026, before any variant was
# run. Each test is a ground law proven by evaluation ({==}); a variant fails a test when evaluation gives
# another value.
import Base
import ./core.bend as Core

law u01_growing_when_interval_above_zero:
  {Core.verdict_of(False{}, Core.Pos{0n}, Core.Pos{1n}) == Core.Growing{} : Core.Verdict}
def u01_growing_when_interval_above_zero():
  {==}

law u02_uncertain_when_lower_bound_zero:
  {Core.verdict_of(False{}, Core.Zer{}, Core.Pos{0n}) == Core.Uncertain{} : Core.Verdict}
def u02_uncertain_when_lower_bound_zero():
  {==}

law u03_uncertain_when_interval_straddles_zero:
  {Core.verdict_of(False{}, Core.Neg{0n}, Core.Pos{0n}) == Core.Uncertain{} : Core.Verdict}
def u03_uncertain_when_interval_straddles_zero():
  {==}

law u04_uncertain_when_upper_bound_zero:
  {Core.verdict_of(False{}, Core.Neg{0n}, Core.Zer{}) == Core.Uncertain{} : Core.Verdict}
def u04_uncertain_when_upper_bound_zero():
  {==}

law u05_declining_when_interval_below_zero:
  {Core.verdict_of(False{}, Core.Neg{1n}, Core.Neg{0n}) == Core.Declining{} : Core.Verdict}
def u05_declining_when_interval_below_zero():
  {==}

law u06_uncertain_when_interval_is_zero:
  {Core.verdict_of(False{}, Core.Zer{}, Core.Zer{}) == Core.Uncertain{} : Core.Verdict}
def u06_uncertain_when_interval_is_zero():
  {==}

law u07_drift_overrides_growth:
  {Core.verdict_of(True{}, Core.Pos{0n}, Core.Pos{1n}) == Core.UncertainObservation{} : Core.Verdict}
def u07_drift_overrides_growth():
  {==}

law u08_drift_overrides_decline:
  {Core.verdict_of(True{}, Core.Neg{1n}, Core.Neg{0n}) == Core.UncertainObservation{} : Core.Verdict}
def u08_drift_overrides_decline():
  {==}

law u09_growing_licenses_increase:
  {Core.licensed(Core.ClaimUp{}, Core.Growing{}, False{}) == True{} : Bool}
def u09_growing_licenses_increase():
  {==}

law u10_no_outbreak_claim_without_ascertainment:
  {Core.licensed(Core.ClaimOutbreakUp{}, Core.Growing{}, False{}) == False{} : Bool}
def u10_no_outbreak_claim_without_ascertainment():
  {==}

law u11_outbreak_claim_with_ascertainment:
  {Core.licensed(Core.ClaimOutbreakUp{}, Core.Growing{}, True{}) == True{} : Bool}
def u11_outbreak_claim_with_ascertainment():
  {==}

law u12_declining_licenses_decrease:
  {Core.licensed(Core.ClaimDown{}, Core.Declining{}, False{}) == True{} : Bool}
def u12_declining_licenses_decrease():
  {==}

law u13_no_outbreak_decline_without_ascertainment:
  {Core.licensed(Core.ClaimOutbreakDown{}, Core.Declining{}, False{}) == False{} : Bool}
def u13_no_outbreak_decline_without_ascertainment():
  {==}

law u14_uncertain_licenses_unsure:
  {Core.licensed(Core.ClaimUnsure{}, Core.Uncertain{}, False{}) == True{} : Bool}
def u14_uncertain_licenses_unsure():
  {==}

law u15_observation_licenses_reporting:
  {Core.licensed(Core.ClaimReporting{}, Core.UncertainObservation{}, False{}) == True{} : Bool}
def u15_observation_licenses_reporting():
  {==}

law u16_growing_does_not_license_decrease:
  {Core.licensed(Core.ClaimDown{}, Core.Growing{}, False{}) == False{} : Bool}
def u16_growing_does_not_license_decrease():
  {==}

law u17_observation_does_not_license_increase:
  {Core.licensed(Core.ClaimUp{}, Core.UncertainObservation{}, False{}) == False{} : Bool}
def u17_observation_does_not_license_increase():
  {==}

law u18_monday_start_has_full_week:
  {Core.first_week_days(Core.Mon{}) == 7n : Nat}
def u18_monday_start_has_full_week():
  {==}

law u19_sunday_start_has_one_day:
  {Core.first_week_days(Core.Sun{}) == 1n : Nat}
def u19_sunday_start_has_one_day():
  {==}

law u20_wednesday_start_has_five_days:
  {Core.first_week_days(Core.Wed{}) == 5n : Nat}
def u20_wednesday_start_has_five_days():
  {==}

law u21_age_below_range:
  {Core.in_age(Core.Range{3n, 5n}, Core.Known{2n}) == False{} : Bool}
def u21_age_below_range():
  {==}

law u22_age_at_lower_bound:
  {Core.in_age(Core.Range{3n, 5n}, Core.Known{3n}) == True{} : Bool}
def u22_age_at_lower_bound():
  {==}

law u23_age_inside_range:
  {Core.in_age(Core.Range{3n, 5n}, Core.Known{4n}) == True{} : Bool}
def u23_age_inside_range():
  {==}

law u24_age_at_upper_bound:
  {Core.in_age(Core.Range{3n, 5n}, Core.Known{5n}) == True{} : Bool}
def u24_age_at_upper_bound():
  {==}

law u25_age_above_range:
  {Core.in_age(Core.Range{3n, 5n}, Core.Known{6n}) == False{} : Bool}
def u25_age_above_range():
  {==}

law u26_unknown_age_outside_range:
  {Core.in_age(Core.Range{3n, 5n}, Core.Unknown{}) == False{} : Bool}
def u26_unknown_age_outside_range():
  {==}

law u27_single_age_range:
  {Core.in_age(Core.Range{4n, 4n}, Core.Known{4n}) == True{} : Bool}
def u27_single_age_range():
  {==}

law u28_all_ages_include_unknown:
  {Core.in_age(Core.AllAges{}, Core.Unknown{}) == True{} : Bool}
def u28_all_ages_include_unknown():
  {==}

law u29_reversed_range_admits_nobody:
  {Core.in_age(Core.Range{5n, 3n}, Core.Known{4n}) == False{} : Bool}
def u29_reversed_range_admits_nobody():
  {==}
