# spec.bend - the intended meaning of the decision logic, written independently of core.bend (v0.7).
#
# LAWS_v2.bend states its laws with these predicates, not with core.bend's own helpers, so an edit that
# changes a helper in core.bend (say Z.is_pos) and the behaviour that uses it together cannot keep the laws
# true by changing what they mean. Only core.bend's types are shared. Protected: framework/ is outside the
# agent's write scope.
import Base
import ./core.bend as Core

# ---- Booleans -----------------------------------------------------------------------------------------
def beq(a: Bool, b: Bool) -> Bool:
  match a b:
    case True{} True{}:
      True{}
    case True{} False{}:
      False{}
    case False{} True{}:
      False{}
    case False{} False{}:
      True{}

# ---- interval bounds by sign: Neg{n} = -(n+1), Zer = 0, Pos{n} = n+1 ------------------------------------
def pos(z: Core.Z) -> Bool:
  match z:
    case Core.Neg{n}:
      False{}
    case Core.Zer{}:
      False{}
    case Core.Pos{n}:
      True{}

def neg(z: Core.Z) -> Bool:
  match z:
    case Core.Neg{n}:
      True{}
    case Core.Zer{}:
      False{}
    case Core.Pos{n}:
      False{}

# le: lo <= hi, i.e. an interval the model can produce
def le(lo: Core.Z, hi: Core.Z) -> Bool:
  match lo hi:
    case Core.Neg{n} Core.Neg{m}:
      Nat.is_le(m, n)
    case Core.Neg{n} Core.Zer{}:
      True{}
    case Core.Neg{n} Core.Pos{m}:
      True{}
    case Core.Zer{} Core.Neg{m}:
      False{}
    case Core.Zer{} Core.Zer{}:
      True{}
    case Core.Zer{} Core.Pos{m}:
      True{}
    case Core.Pos{n} Core.Neg{m}:
      False{}
    case Core.Pos{n} Core.Zer{}:
      False{}
    case Core.Pos{n} Core.Pos{m}:
      Nat.is_le(n, m)

# ---- verdicts -------------------------------------------------------------------------------------------
def observation(v: Core.Verdict) -> Bool:
  match v:
    case Core.UncertainObservation{}:
      True{}
    case Core.Growing{}:
      False{}
    case Core.Declining{}:
      False{}
    case Core.Uncertain{}:
      False{}

def growing(v: Core.Verdict) -> Bool:
  match v:
    case Core.UncertainObservation{}:
      False{}
    case Core.Growing{}:
      True{}
    case Core.Declining{}:
      False{}
    case Core.Uncertain{}:
      False{}

def declining(v: Core.Verdict) -> Bool:
  match v:
    case Core.UncertainObservation{}:
      False{}
    case Core.Growing{}:
      False{}
    case Core.Declining{}:
      True{}
    case Core.Uncertain{}:
      False{}

def uncertain(v: Core.Verdict) -> Bool:
  match v:
    case Core.UncertainObservation{}:
      False{}
    case Core.Growing{}:
      False{}
    case Core.Declining{}:
      False{}
    case Core.Uncertain{}:
      True{}

# ---- claims: the claim each verdict licenses (core.smt2 licensed_*, protocol.smt2) ------------------------
def licensed(c: Core.Claim, v: Core.Verdict, asc: Bool) -> Bool:
  match c:
    case Core.ClaimUp{}:
      growing(v)
    case Core.ClaimDown{}:
      declining(v)
    case Core.ClaimUnsure{}:
      uncertain(v)
    case Core.ClaimReporting{}:
      observation(v)
    case Core.ClaimOutbreakUp{}:
      Bool.and(growing(v), asc)
    case Core.ClaimOutbreakDown{}:
      Bool.and(declining(v), asc)

# ---- ISO weeks: days since Monday ---------------------------------------------------------------------------
def idx(d: Core.Weekday) -> Nat:
  match d:
    case Core.Mon{}:
      0n
    case Core.Tue{}:
      1n
    case Core.Wed{}:
      2n
    case Core.Thu{}:
      3n
    case Core.Fri{}:
      4n
    case Core.Sat{}:
      5n
    case Core.Sun{}:
      6n

# ---- population by age (peco.smt2 pop_age): both bounds inclusive; lo > hi admits nobody -------------------
def in_range(lo: Nat, hi: Nat, +a: Nat) -> Bool:
  Bool.and(Nat.is_le(lo, a), Nat.is_le(a, hi))

def in_age(rule: Core.AgeRule, age: Core.Age) -> Bool:
  match rule:
    case Core.AllAges{}:
      True{}
    case Core.Range{lo, hi}:
      match age:
        case Core.Known{a}:
          in_range(lo, hi, a)
        case Core.Unknown{}:
          False{}
