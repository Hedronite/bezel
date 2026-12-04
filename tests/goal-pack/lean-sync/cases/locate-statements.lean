inductive Tag where
  | A
  | B

inductive Row where
  | Pass
  | Fail

structure Count where
  n : Nat

def anyFail (xs : List Tag) : Bool :=
  xs.any (· == Tag.B)

theorem failDominates (xs : List Tag) (h : anyFail xs = true) :
    score xs = Row.Fail

theorem addComm (a b : Nat) : a + b = b + a
