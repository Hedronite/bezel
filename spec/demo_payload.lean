namespace DemoPayload

inductive Tag where
  | A
  | B
  | C
  | D
  | E
  deriving DecidableEq

inductive Row where
  | Pass
  | Fail
  | Gap
  | Skip
  | Idle
  | Unset
  deriving DecidableEq

inductive Span where
  | Invalid
  | Valid (day : Nat)
  deriving DecidableEq

def rank : Row → Nat
  | .Pass => 0
  | .Unset => 1
  | .Idle => 2
  | .Skip => 3
  | .Gap => 4
  | .Fail => 5

def all_ok (xs : List Tag) : Bool :=
  xs.all fun t => decide (t == Tag.A)

def any_fail (xs : List Tag) : Bool :=
  match xs with
  | [] => false
  | t :: rest => (t == Tag.D) || any_fail rest

def scoreNat (xs : List Tag) : Nat :=
  if any_fail xs then 5
  else if all_ok xs then 0
  else if xs.isEmpty then 1
  else 4

def score (xs : List Tag) : Row :=
  match scoreNat xs with
  | 0 => Row.Pass
  | 1 => Row.Unset
  | 5 => Row.Fail
  | _ => Row.Gap

def combine (xs : List Tag) (missed : Bool) : Row :=
  if any_fail xs then Row.Fail
  else if missed then Row.Gap
  else if xs.isEmpty then Row.Unset
  else if all_ok xs then Row.Pass
  else Row.Gap

def cat (a b : List Tag) : List Tag := a ++ b

def active (e : Span) (today : Nat) : Bool :=
  match e with
  | .Valid d => today < d
  | .Invalid => false

private theorem any_fail_append (a b : List Tag) :
    any_fail (a ++ b) = (any_fail a || any_fail b) := by
  induction a with
  | nil => simp [any_fail]
  | cons t rest ih => simp [any_fail, ih, Bool.or_assoc, Bool.or_left_comm, Bool.or_comm]

private theorem all_ok_append (a b : List Tag) :
    all_ok (a ++ b) = (all_ok a && all_ok b) := by
  induction a with
  | nil => simp [all_ok]
  | cons t rest ih => simp [all_ok, ih, Bool.and_assoc, Bool.and_left_comm, Bool.and_comm]

private theorem isEmpty_append_eq (a b : List Tag) :
    (a ++ b).isEmpty = (b ++ a).isEmpty := by
  induction a with
  | nil => cases b <;> simp
  | cons t as ih => cases b <;> simp [ih]

theorem fail_dominates (xs : List Tag) (h : any_fail xs = true) :
    score xs = Row.Fail := by
  simp [score, scoreNat, h]

theorem pass_needs_all (xs : List Tag) (missed : Bool)
    (h : combine xs missed = Row.Pass) :
    all_ok xs = true ∧ missed = false := by
  unfold combine at h
  by_cases hf : any_fail xs
  · simp [hf] at h
  · by_cases hm : missed
    · simp [hf, hm] at h
    · by_cases he : xs.isEmpty
      · simp [hf, hm, he, all_ok] at h
      · by_cases ha : all_ok xs
        · exact ⟨ha, Bool.eq_false_of_ne_true hm⟩
        · simp [hf, hm, he, ha] at h

theorem order_irrelevant (a b : List Tag) :
    combine (cat a b) false = combine (cat b a) false := by
  unfold combine cat
  simp only [false_or, Bool.false_eq_true, false_and, any_fail_append, all_ok_append, Bool.or_comm,
    Bool.and_comm, isEmpty_append_eq]

private theorem any_fail_cons (t : Tag) (xs : List Tag) :
    any_fail (t :: xs) = ((t == Tag.D) || any_fail xs) := by simp [any_fail]

private theorem all_ok_cons (t : Tag) (xs : List Tag) :
    all_ok (t :: xs) = ((t == Tag.A) && all_ok xs) := by
  cases t <;> simp [all_ok, List.all_cons]

private theorem scoreNat_mono (t : Tag) (xs : List Tag) :
    scoreNat xs ≤ scoreNat (t :: xs) := by
  induction xs generalizing t with
  | nil => cases t <;> simp [scoreNat, any_fail, all_ok]
  | cons x xs ih =>
      cases t <;> cases x <;> simp [scoreNat, any_fail, all_ok, any_fail_cons, all_ok_cons] <;>
        grind

private theorem rank_eq_scoreNat (xs : List Tag) : rank (score xs) = scoreNat xs := by
  unfold score scoreNat rank
  by_cases h5 : any_fail xs <;> by_cases ha : all_ok xs <;> by_cases he : xs.isEmpty <;> simp [h5, ha, he]

theorem more_tags_never_better (t : Tag) (xs : List Tag) :
    rank (score xs) ≤ rank (score (t :: xs)) := by
  rw [rank_eq_scoreNat, rank_eq_scoreNat]
  exact scoreNat_mono t xs

theorem invalid_span_covers_nothing (e : Span) (today : Nat)
    (h : active e today = true) :
    ∃ d, e = Span.Valid d ∧ today < d := by
  match e with
  | .Valid d =>
    refine ⟨d, rfl, ?lt⟩
    simpa [active] using h
  | .Invalid =>
    simp [active] at h