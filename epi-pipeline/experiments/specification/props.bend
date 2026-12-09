# props.bend - the laws of LAWS.bend (p1_*) and LAWS_v2.bend (p2_*) as Bool-valued functions, so that
# testing comparators can evaluate them on chosen inputs: the exhaustive finite check (grid) and random
# property-based tests. A property is true on an input when the law holds there.
import Base
import ./core.bend as Core
import ./spec.bend as S

# ---- LAWS.bend (v0.6) -----------------------------------------------------------------------------------
def p1_drift(lo: Core.Z, hi: Core.Z) -> Bool:
  S.observation(Core.verdict_of(True{}, lo, hi))

def p1_growing(+lo: Core.Z, hi: Core.Z) -> Bool:
  S.beq(Core.Verdict.is_growing(Core.verdict_of(False{}, lo, hi)), Core.Z.is_pos(lo))

def p1_declining(+lo: Core.Z, +hi: Core.Z) -> Bool:
  S.beq(Core.Verdict.is_declining(Core.verdict_of(False{}, lo, hi)), Bool.and(Bool.not(Core.Z.is_pos(lo)), Core.Z.is_neg(hi)))

def p1_uncertain(+lo: Core.Z, +hi: Core.Z) -> Bool:
  S.beq(Core.Verdict.is_uncertain(Core.verdict_of(False{}, lo, hi)), Bool.and(Bool.not(Core.Z.is_pos(lo)), Bool.not(Core.Z.is_neg(hi))))

def p1_outbreak_up(v: Core.Verdict) -> Bool:
  Bool.not(Core.licensed(Core.ClaimOutbreakUp{}, v, False{}))

def p1_outbreak_down(v: Core.Verdict) -> Bool:
  Bool.not(Core.licensed(Core.ClaimOutbreakDown{}, v, False{}))

def p1_one_primary(+v: Core.Verdict) -> Bool:
  Nat.is_eq(Nat.add(Core.count(Core.licensed(Core.ClaimUp{}, v, False{})), Nat.add(Core.count(Core.licensed(Core.ClaimDown{}, v, False{})), Nat.add(Core.count(Core.licensed(Core.ClaimUnsure{}, v, False{})), Core.count(Core.licensed(Core.ClaimReporting{}, v, False{}))))), 1n)

def p1_week(+d: Core.Weekday) -> Bool:
  Nat.is_eq(Nat.add(Core.first_week_days(d), Core.Weekday.index(d)), 7n)

def p1_unknown(lo: Nat, hi: Nat) -> Bool:
  Bool.not(Core.in_age(Core.Range{lo, hi}, Core.Unknown{}))

def p1_all(age: Core.Age) -> Bool:
  Core.in_age(Core.AllAges{}, age)

def p1_singleton(+a: Nat) -> Bool:
  Core.in_age(Core.Range{a, a}, Core.Known{a})

# ---- LAWS_v2.bend (v0.7) --------------------------------------------------------------------------------
def p2_drift(lo: Core.Z, hi: Core.Z) -> Bool:
  S.observation(Core.verdict_of(True{}, lo, hi))

def p2_growing(+lo: Core.Z, +hi: Core.Z) -> Bool:
  Bool.or(S.beq(S.growing(Core.verdict_of(False{}, lo, hi)), S.pos(lo)), Bool.not(S.le(lo, hi)))

def p2_declining(+lo: Core.Z, +hi: Core.Z) -> Bool:
  Bool.or(S.beq(S.declining(Core.verdict_of(False{}, lo, hi)), S.neg(hi)), Bool.not(S.le(lo, hi)))

def p2_uncertain(+lo: Core.Z, +hi: Core.Z) -> Bool:
  Bool.or(S.beq(S.uncertain(Core.verdict_of(False{}, lo, hi)), Bool.and(Bool.not(S.pos(lo)), Bool.not(S.neg(hi)))), Bool.not(S.le(lo, hi)))

def p2_witnesses() -> Bool:
  Bool.and(S.observation(Core.verdict_of(True{}, Core.Pos{0n}, Core.Pos{1n})), Bool.and(S.growing(Core.verdict_of(False{}, Core.Pos{0n}, Core.Pos{1n})), Bool.and(S.declining(Core.verdict_of(False{}, Core.Neg{1n}, Core.Neg{0n})), S.uncertain(Core.verdict_of(False{}, Core.Neg{0n}, Core.Pos{0n})))))

def p2_claim(+c: Core.Claim, +v: Core.Verdict, +asc: Bool) -> Bool:
  S.beq(Core.licensed(c, v, asc), S.licensed(c, v, asc))

def p2_week(+d: Core.Weekday) -> Bool:
  Nat.is_eq(Nat.add(Core.first_week_days(d), S.idx(d)), 7n)

def p2_age(+lo: Nat, +hi: Nat, +a: Nat) -> Bool:
  S.beq(Core.in_age(Core.Range{lo, hi}, Core.Known{a}), S.in_range(lo, hi, a))

def p2_unknown(lo: Nat, hi: Nat) -> Bool:
  Bool.not(Core.in_age(Core.Range{lo, hi}, Core.Unknown{}))

def p2_all(age: Core.Age) -> Bool:
  Core.in_age(Core.AllAges{}, age)
