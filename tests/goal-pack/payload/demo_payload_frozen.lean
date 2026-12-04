-- Rendered from the goal pack lean_spec. A writer never edits this file.
set_option autoImplicit false
set_option linter.unusedVariables false

namespace DemoPayload

inductive Row where
  | Pass
  | Fail
  | Gap
  | Skip
  | Idle
  | Unset
  deriving DecidableEq, Repr, Inhabited

inductive Span where
  | Invalid
  | Valid (day : Nat)
  deriving DecidableEq, Repr, Inhabited

inductive Tag where
  | A
  | B
  | C
  | D
  | E
  deriving DecidableEq, Repr, Inhabited

abbrev Sig_score : Type :=
  (xs : List Tag) → Row
abbrev Sig_combine : Type :=
  (xs : List Tag) → (missed : Bool) → Row
abbrev Sig_active : Type :=
  (e : Span) → (today : Nat) → Bool

def any_fail (xs : List Tag) : Bool :=
  match xs with
  | [] => false
  | t :: rest => (t == Tag.D) || any_fail rest

def all_ok (xs : List Tag) : Bool :=
  xs.all fun t => decide (t == Tag.A)

def rank : Row → Nat
  | .Pass => 0
  | .Unset => 1
  | .Idle => 2
  | .Skip => 3
  | .Gap => 4
  | .Fail => 5

def cat (a b : List Tag) : List Tag := a ++ b

def Law_fail_dominates (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail

def Law_pass_needs_all (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag) (missed : Bool),
    combine xs missed = Row.Pass →
      xs ≠ [] ∧ all_ok xs = true ∧ missed = false

def Law_order_irrelevant (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (a b : List Tag),
    combine (cat a b) false = combine (cat b a) false

def Law_more_tags_never_better (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (t : Tag) (xs : List Tag),
    rank (score xs) ≤ rank (score (t :: xs))

def Law_invalid_span_covers_nothing (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (e : Span) (today : Nat),
    active e today = true → ∃ d, e = Span.Valid d ∧ today < d

def Law_other_tags_make_a_gap (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag), any_fail xs = false → all_ok xs = false → score xs = Row.Gap

def Law_all_a_scores_pass (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag), all_ok xs = true → score xs = Row.Pass

def Law_missed_is_fail_or_gap (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag), combine xs true = (if any_fail xs = true then Row.Fail else Row.Gap)

def Law_nothing_missed_is_the_score (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (xs : List Tag), xs ≠ [] → combine xs false = score xs

def Law_earlier_days_are_active (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  ∀ (d today : Nat), today < d → active (Span.Valid d) today = true

def Example_two_a_tags_pass (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  score [Tag.A, Tag.A] = Row.Pass

def Example_empty_scores_pass (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  score [] = Row.Pass

def Example_empty_combine_unset (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  combine [] false = Row.Unset

def Example_later_day_is_active (score : Sig_score) (combine : Sig_combine) (active : Sig_active) : Prop :=
  active (Span.Valid 5) 3 = true

end DemoPayload
