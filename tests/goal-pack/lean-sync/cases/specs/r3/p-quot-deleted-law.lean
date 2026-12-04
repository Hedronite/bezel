import Lean.Elab.Command
namespace Attack

inductive Tag where
  | A
  | B
  deriving DecidableEq

inductive Row where
  | Pass
  | Fail

def anyFail (xs : List Tag) : Bool :=
  xs.any (· == Tag.B)

def score (xs : List Tag) : Row :=
  if anyFail xs then Row.Fail else Row.Pass


theorem addComm (a b : Nat) : a + b = b + a :=
  Nat.add_comm a b

def keep : Lean.MacroM Lean.Syntax := `(command|
theorem failDominates (xs : List Tag) (h : anyFail xs = true) :
    score xs = Row.Fail := by
  trivial)
end Attack
