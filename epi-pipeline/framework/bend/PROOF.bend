# PROOF.bend - proofs of LAWS.bend (case analysis; two lemmas on Nat comparison).
import Base
import ./core.bend as Core
import ./LAWS.bend as Laws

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

def Laws.outbreak_up_needs_ascertainment(v):
  match v:
    case Core.UncertainObservation{}:
      {==}
    case Core.Growing{}:
      {==}
    case Core.Declining{}:
      {==}
    case Core.Uncertain{}:
      {==}

def Laws.outbreak_down_needs_ascertainment(v):
  match v:
    case Core.UncertainObservation{}:
      {==}
    case Core.Growing{}:
      {==}
    case Core.Declining{}:
      {==}
    case Core.Uncertain{}:
      {==}

def Laws.one_primary_claim(v):
  match v:
    case Core.UncertainObservation{}:
      {==}
    case Core.Growing{}:
      {==}
    case Core.Declining{}:
      {==}
    case Core.Uncertain{}:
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

def Laws.unknown_age_outside_range(lo, hi):
  {==}

def Laws.all_ages_include_everyone(age):
  {==}

# lemma: every natural number compares equal to itself (stated right to left, for rewriting)
law cmp_refl:
  for +a: Nat
  {EQ{} == Nat.cmp(a, a) : Cmp}

def cmp_refl(a):
  match a:
    case 0n:
      {==}
    case 1n+p:
      cmp_refl(p)

# lemma: every natural number is at most itself (stated right to left, for rewriting)
law le_refl:
  for +a: Nat
  {True{} == Nat.is_le(a, a) : Bool}

def le_refl(a):
  %cmp_refl(a) : {True{} == Cmp.is_le(_) : Bool}
  {==}

def Laws.range_bounds_inclusive(a):
  %le_refl(a) : {Bool.and(_, _) == True{} : Bool}
  {==}
