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

theorem failDominates (xs : List Tag) (h : anyFail xs = true) :
    score xs = Row.Fail := by
  simp [score, h]

theorem addComm (a b : Nat) : a + b = b + a :=
  Nat.add_comm a b

end Attack

inductive Box where
  | mk :
    Nat → Box

theorem boxRefl (n : Nat) : Box.mk n = Box.mk n := rfl
