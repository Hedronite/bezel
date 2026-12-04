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


mutual
def ping : Nat → Nat
  | 0 => 0
  | n + 1 => pong n
def pong : Nat → Nat
  | 0 => 0
  | n + 1 => ping n
end

end Attack
