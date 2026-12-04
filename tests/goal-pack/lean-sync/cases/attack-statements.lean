inductive Tag where
  | A
  | B

inductive Row where
  | Pass
  | Fail

def anyFail (xs : List Tag) : Bool :=
  xs.any (· == Tag.B)

def score (xs : List Tag) : Row :=
  if anyFail xs then Row.Fail else Row.Pass

theorem failDominates (xs : List Tag) (h : anyFail xs = true) :
    score xs = Row.Fail

theorem addComm (a b : Nat) : a + b = b + a