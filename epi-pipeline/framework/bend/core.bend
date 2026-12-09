# core.bend - the decision logic of epi-pipeline as one proven definition.
#
# The R stages and validators implement these rules; framework/formal/theory/core.smt2 states them for Z3.
# Here the rules are code that runs AND satisfies the laws in LAWS.bend for every input, so an edit that
# breaks a law is refused before any run (bend PROOF.bend).
import Base

# ---- signed quantities -----------------------------------------------------------------------------
# A bound of the 95% interval of the growth rate r, by sign. Neg{n} and Pos{n} carry the magnitude in
# fixed units (n + 1 units); only the sign enters the decision rule.
type Z is Data:
  Neg{n: Nat}
  Zer{}
  Pos{n: Nat}

def Z.is_pos(z: Z) -> Bool:
  match z:
    case Neg{n}:
      False{}
    case Zer{}:
      False{}
    case Pos{n}:
      True{}

def Z.is_neg(z: Z) -> Bool:
  match z:
    case Neg{n}:
      True{}
    case Zer{}:
      False{}
    case Pos{n}:
      False{}

# ---- verdicts (core.smt2: verdict_of) ----------------------------------------------------------------
type Verdict is Data:
  UncertainObservation{}
  Growing{}
  Declining{}
  Uncertain{}

def Verdict.is_growing(v: Verdict) -> Bool:
  match v:
    case UncertainObservation{}:
      False{}
    case Growing{}:
      True{}
    case Declining{}:
      False{}
    case Uncertain{}:
      False{}

def Verdict.is_declining(v: Verdict) -> Bool:
  match v:
    case UncertainObservation{}:
      False{}
    case Growing{}:
      False{}
    case Declining{}:
      True{}
    case Uncertain{}:
      False{}

def Verdict.is_uncertain(v: Verdict) -> Bool:
  match v:
    case UncertainObservation{}:
      False{}
    case Growing{}:
      False{}
    case Declining{}:
      False{}
    case Uncertain{}:
      True{}

# pick: the verdict from "lower bound above 0" and "upper bound below 0", in that order
def pick(lower_positive: Bool, upper_negative: Bool) -> Verdict:
  match lower_positive:
    case True{}:
      Growing{}
    case False{}:
      match upper_negative:
        case True{}:
          Declining{}
        case False{}:
          Uncertain{}

# verdict_of: a drift in onset-date completeness overrides the interval
def verdict_of(drift: Bool, lo: Z, hi: Z) -> Verdict:
  match drift:
    case True{}:
      UncertainObservation{}
    case False{}:
      pick(Z.is_pos(lo), Z.is_neg(hi))

# ---- claims (core.smt2: licensed_*) ------------------------------------------------------------------
type Claim is Data:
  ClaimUp{}
  ClaimDown{}
  ClaimUnsure{}
  ClaimReporting{}
  ClaimOutbreakUp{}
  ClaimOutbreakDown{}

# licensed: may a report with verdict v make claim c, given whether stable case ascertainment is assumed?
def licensed(c: Claim, v: Verdict, asc: Bool) -> Bool:
  match c:
    case ClaimUp{}:
      Verdict.is_growing(v)
    case ClaimDown{}:
      Verdict.is_declining(v)
    case ClaimUnsure{}:
      Verdict.is_uncertain(v)
    case ClaimReporting{}:
      match v:
        case UncertainObservation{}:
          True{}
        case Growing{}:
          False{}
        case Declining{}:
          False{}
        case Uncertain{}:
          False{}
    case ClaimOutbreakUp{}:
      Bool.and(Verdict.is_growing(v), asc)
    case ClaimOutbreakDown{}:
      Bool.and(Verdict.is_declining(v), asc)

# ---- ISO weeks (core.smt2: monday) --------------------------------------------------------------------
type Weekday is Data:
  Mon{}
  Tue{}
  Wed{}
  Thu{}
  Fri{}
  Sat{}
  Sun{}

# days since the Monday that starts the ISO week
def Weekday.index(d: Weekday) -> Nat:
  match d:
    case Mon{}:
      0n
    case Tue{}:
      1n
    case Wed{}:
      2n
    case Thu{}:
      3n
    case Fri{}:
      4n
    case Sat{}:
      5n
    case Sun{}:
      6n

# days from a series' first day to the end of its first ISO week (inclusive)
def first_week_days(d: Weekday) -> Nat:
  match d:
    case Mon{}:
      7n
    case Tue{}:
      6n
    case Wed{}:
      5n
    case Thu{}:
      4n
    case Fri{}:
      3n
    case Sat{}:
      2n
    case Sun{}:
      1n

# ---- population (peco.smt2: pop_age) ----------------------------------------------------------------
type Age is Data:
  Known{years: Nat}
  Unknown{}

type AgeRule is Data:
  AllAges{}
  Range{lo: Nat, hi: Nat}

# in_age: is a case of this age in the population? With an age range, unknown age is outside.
def in_age(rule: AgeRule, age: Age) -> Bool:
  match rule:
    case AllAges{}:
      True{}
    case Range{lo, hi}:
      match age:
        case Known{+a}:
          Bool.and(Nat.is_le(lo, a), Nat.is_le(a, hi))
        case Unknown{}:
          False{}

# count: 1 for True, 0 for False
def count(b: Bool) -> Nat:
  match b:
    case False{}:
      0n
    case True{}:
      1n
