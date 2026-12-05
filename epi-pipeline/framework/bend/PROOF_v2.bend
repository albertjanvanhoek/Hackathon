# PROOF_v2.bend - proofs of LAWS_v2.bend. Every proof splits on all constructors of its inputs, so a
# benign rewrite that still computes the same values keeps its proof (v0.7).
import Base
import ./core.bend as Core
import ./spec.bend as S
import ./LAWS_v2.bend as Laws

def Laws.drift_overrides(lo, hi):
  {==}

def Laws.growing_iff_lower_positive(lo, hi):
  match lo hi:
    case Core.Neg{n} Core.Neg{m}:
      {==}
    case Core.Neg{n} Core.Zer{}:
      {==}
    case Core.Neg{n} Core.Pos{m}:
      {==}
    case Core.Zer{} Core.Neg{m}:
      {==}
    case Core.Zer{} Core.Zer{}:
      {==}
    case Core.Zer{} Core.Pos{m}:
      {==}
    case Core.Pos{n} Core.Neg{m}:
      {==}
    case Core.Pos{n} Core.Zer{}:
      {==}
    case Core.Pos{n} Core.Pos{m}:
      {==}

def Laws.declining_iff_upper_negative(lo, hi):
  match lo hi:
    case Core.Neg{n} Core.Neg{m}:
      {==}
    case Core.Neg{n} Core.Zer{}:
      {==}
    case Core.Neg{n} Core.Pos{m}:
      {==}
    case Core.Zer{} Core.Neg{m}:
      {==}
    case Core.Zer{} Core.Zer{}:
      {==}
    case Core.Zer{} Core.Pos{m}:
      {==}
    case Core.Pos{n} Core.Neg{m}:
      {==}
    case Core.Pos{n} Core.Zer{}:
      {==}
    case Core.Pos{n} Core.Pos{m}:
      {==}

def Laws.uncertain_iff_interval_includes_zero(lo, hi):
  match lo hi:
    case Core.Neg{n} Core.Neg{m}:
      {==}
    case Core.Neg{n} Core.Zer{}:
      {==}
    case Core.Neg{n} Core.Pos{m}:
      {==}
    case Core.Zer{} Core.Neg{m}:
      {==}
    case Core.Zer{} Core.Zer{}:
      {==}
    case Core.Zer{} Core.Pos{m}:
      {==}
    case Core.Pos{n} Core.Neg{m}:
      {==}
    case Core.Pos{n} Core.Zer{}:
      {==}
    case Core.Pos{n} Core.Pos{m}:
      {==}

def Laws.witness_observation():
  {==}

def Laws.witness_growing():
  {==}

def Laws.witness_declining():
  {==}

def Laws.witness_uncertain():
  {==}

def Laws.up_iff_growing(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.down_iff_declining(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.unsure_iff_uncertain(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.reporting_iff_observation(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.outbreak_up_iff_growing_and_ascertainment(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.outbreak_down_iff_declining_and_ascertainment(v, asc):
  match v asc:
    case Core.UncertainObservation{} True{}:
      {==}
    case Core.UncertainObservation{} False{}:
      {==}
    case Core.Growing{} True{}:
      {==}
    case Core.Growing{} False{}:
      {==}
    case Core.Declining{} True{}:
      {==}
    case Core.Declining{} False{}:
      {==}
    case Core.Uncertain{} True{}:
      {==}
    case Core.Uncertain{} False{}:
      {==}

def Laws.first_week_ends_on_sunday(d):
  match d:
    case Core.Mon{}:
      {==}
    case Core.Tue{}:
      {==}
    case Core.Wed{}:
      {==}
    case Core.Thu{}:
      {==}
    case Core.Fri{}:
      {==}
    case Core.Sat{}:
      {==}
    case Core.Sun{}:
      {==}

def Laws.age_range_membership(lo, hi, a):
  {==}

def Laws.unknown_age_outside_range(lo, hi):
  {==}

def Laws.all_ages_include_everyone(age):
  {==}
