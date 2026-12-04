import demo_payload_frozen

/-! Writer module of the payload fixture. See `demo_payload_frozen.lean`. -/

namespace DemoPayload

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

theorem fail_dominates : Law_fail_dominates score combine active := by
  intro xs h
  simp [score, scoreNat, h]

theorem pass_needs_all : Law_pass_needs_all score combine active := by
  intro xs missed h
  unfold combine at h
  by_cases hf : any_fail xs
  · simp [hf] at h
  · by_cases hm : missed
    · simp [hf, hm] at h
    · by_cases he : xs.isEmpty
      · simp [hf, hm, he] at h
      · by_cases ha : all_ok xs
        · refine ⟨?_, ha, Bool.eq_false_of_ne_true hm⟩
          intro hn
          simp [hn] at he
        · simp [hf, hm, he, ha] at h

theorem order_irrelevant : Law_order_irrelevant score combine active := by
  intro a b
  unfold combine cat
  simp only [any_fail_append, all_ok_append, Bool.or_comm, Bool.and_comm, isEmpty_append_eq]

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

theorem more_tags_never_better : Law_more_tags_never_better score combine active := by
  intro t xs
  rw [rank_eq_scoreNat, rank_eq_scoreNat]
  exact scoreNat_mono t xs

theorem invalid_span_covers_nothing : Law_invalid_span_covers_nothing score combine active := by
  intro e today h
  match e with
  | .Valid d =>
    refine ⟨d, rfl, ?_⟩
    simpa [active] using h
  | .Invalid =>
    simp [active] at h

private theorem no_fail_of_all_ok (xs : List Tag) (h : all_ok xs = true) : any_fail xs = false := by
  induction xs with
  | nil => simp [any_fail]
  | cons t rest ih =>
    rw [all_ok_cons] at h
    simp at h
    obtain ⟨ht, hr⟩ := h
    subst ht
    simp [any_fail_cons, ih hr]

theorem other_tags_make_a_gap : Law_other_tags_make_a_gap score combine active := by
  intro xs hf ha
  have he : xs.isEmpty = false := by
    cases xs with
    | nil => simp [all_ok] at ha
    | cons t rest => rfl
  simp [score, scoreNat, hf, ha, he]

theorem all_a_scores_pass : Law_all_a_scores_pass score combine active := by
  intro xs h
  simp [score, scoreNat, no_fail_of_all_ok xs h, h]

theorem missed_is_fail_or_gap : Law_missed_is_fail_or_gap score combine active := by
  intro xs
  simp [combine]

theorem nothing_missed_is_the_score : Law_nothing_missed_is_the_score score combine active := by
  intro xs h
  have he : xs.isEmpty = false := by
    cases xs with
    | nil => exact absurd rfl h
    | cons t rest => rfl
  by_cases hf : any_fail xs = true <;> by_cases ha : all_ok xs = true <;>
    simp [combine, score, scoreNat, hf, ha, he]

theorem earlier_days_are_active : Law_earlier_days_are_active score combine active := by
  intro d today h
  simp [active, h]

theorem two_a_tags_pass : Example_two_a_tags_pass score combine active := by exact rfl
theorem empty_scores_pass : Example_empty_scores_pass score combine active := by exact rfl
theorem empty_combine_unset : Example_empty_combine_unset score combine active := by exact rfl
theorem later_day_is_active : Example_later_day_is_active score combine active := by exact rfl

end DemoPayload
