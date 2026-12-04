inductive Row where
  | Pass
  | Fail
  | Gap
  | Skip
  | Idle
  | Unset

inductive Span where
  | Invalid
  | Valid (day : Nat)

inductive Tag where
  | A
  | B
  | C
  | D
  | E

def any_fail (xs : List Tag) : Bool :=
  match xs with
  | [] => false
  | t :: rest => (t == Tag.D) || any_fail rest

theorem fail_dominates (xs : List Tag) (h : any_fail xs = true) :
    score xs = Row.Fail

theorem pass_needs_all (xs : List Tag) (missed : Bool)
    (h : combine xs missed = Row.Pass) :
    all_ok xs = true ∧ missed = false

theorem order_irrelevant (a b : List Tag) :
    combine (cat a b) false = combine (cat b a) false

theorem more_tags_never_better (t : Tag) (xs : List Tag) :
    rank (score xs) ≤ rank (score (t :: xs))

theorem invalid_span_covers_nothing (e : Span) (today : Nat)
    (h : active e today = true) :
    ∃ d, e = Span.Valid d ∧ today < d
