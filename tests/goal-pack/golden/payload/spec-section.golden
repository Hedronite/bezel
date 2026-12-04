## Lean spec

- Spec (writer): `tests/goal-pack/payload/demo_payload.lean`
- Frozen (rendered): `tests/goal-pack/payload/demo_payload_frozen.lean`, from `lean/payload/demo_payload_frozen.lean`
- Judge data (rendered): `tests/goal-pack/payload/demo_payload.judge.json`, from `lean/payload/demo_payload.judge.json`
- Namespace: `DemoPayload`
- Corpus cap: 100000; computed total: 3335
- Output: `conformance/demo_payload.json`
- Corpus pin: none; the judge refuses until one is recorded

### Types
- `Row`: Pass, Fail, Gap, Skip, Idle, Unset
- `Span`: Invalid, Valid(day: Nat)
- `Tag`: A, B, C, D, E

### Frozen helpers
- `any_fail`

  ```lean
  def any_fail (xs : List Tag) : Bool :=
    match xs with
    | [] => false
    | t :: rest => (t == Tag.D) || any_fail rest
  ```

- `all_ok`

  ```lean
  def all_ok (xs : List Tag) : Bool :=
    xs.all fun t => decide (t == Tag.A)
  ```

- `rank`

  ```lean
  def rank : Row → Nat
    | .Pass => 0
    | .Unset => 1
    | .Idle => 2
    | .Skip => 3
    | .Gap => 4
    | .Fail => 5
  ```

- `cat`

  ```lean
  def cat (a b : List Tag) : List Tag := a ++ b
  ```


### Functions
- `score`(xs: List(Tag)): Row
- `combine`(xs: List(Tag), missed: Bool): Row
- `active`(e: Span, today: Nat): Bool

### Laws
- **P1** fail_dominates: If any tag in xs is D, the score of xs is Fail.

  ```lean
  ∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail
  ```

- **P2** pass_needs_all: If combine returns Pass, then xs is nonempty, every tag in it is A, and missed is false.

  ```lean
  ∀ (xs : List Tag) (missed : Bool),
    combine xs missed = Row.Pass →
      xs ≠ [] ∧ all_ok xs = true ∧ missed = false
  ```

- **P3** order_irrelevant: With nothing missed, combine gives the same result for a followed by b as for b followed by a.

  ```lean
  ∀ (a b : List Tag),
    combine (cat a b) false = combine (cat b a) false
  ```

- **P4** more_tags_never_better: Putting one more tag in front never lowers the rank of the score, where Pass has rank 0 and Fail rank 5.

  ```lean
  ∀ (t : Tag) (xs : List Tag),
    rank (score xs) ≤ rank (score (t :: xs))
  ```

- **P5** invalid_span_covers_nothing: If a span is active today, it is Valid for some day later than today.

  ```lean
  ∀ (e : Span) (today : Nat),
    active e today = true → ∃ d, e = Span.Valid d ∧ today < d
  ```

### Examples
- **X1** two_a_tags_pass: Two A tags score Pass.

  ```lean
  score [Tag.A, Tag.A] = Row.Pass
  ```

- **X2** empty_scores_pass: An empty tag list scores Pass.

  ```lean
  score [] = Row.Pass
  ```

- **X3** empty_combine_unset: Combining an empty tag list with nothing missed gives Unset.

  ```lean
  combine [] false = Row.Unset
  ```

- **X4** later_day_is_active: A span valid until day 5 is active on day 3.

  ```lean
  active (Span.Valid 5) 3 = true
  ```

### Not machine-checked
- **N1** A Gap result should be looked at by a person. (not formalized: It is about the reader of the result, not about any function here.)

### Unreached outputs
- `combine` never returns `Idle`: No combine path produces Idle.
- `combine` never returns `Skip`: No combine path produces Skip.
- `score` never returns `Idle`: No score path produces Idle.
- `score` never returns `Skip`: No score path produces Skip.
- `score` never returns `Unset`: An empty list scores Pass, because every tag of an empty list is A; law P4 depends on it.

### Ties
- demo-kit `tests/demo_payload_conformance.rs`
- demo-kit `tests/demo_payload_span.rs`
