# Neutral lean_spec shape: payload type, helpers, examples, Nat and list
# domains. Domains 781 + 1562 + 992.
{
  product = "fixture",
  slug = "payload",
  title = "payload lean_spec fixture",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nNeutral payload-sum lean_spec.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["tests/goal-pack/payload/demo_payload.lean", "conformance/demo_payload.json", "tests/demo_payload_conformance.rs", "tests/demo_payload_span.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "tests/goal-pack/payload/demo_payload.lean",
    namespace = "DemoPayload",
    types = {
      Tag = ["A", "B", "C", "D", "E"],
      Row = ["Pass", "Fail", "Gap", "Skip", "Idle", "Unset"],
      Span = { Valid = { day = "Nat" }, Invalid = {} },
    },
    records = {},
    fns = [
      { name = "score", args = [{ name = "xs", type = "List(Tag)" }], returns = "Row" },
      { name = "combine", args = [{ name = "xs", type = "List(Tag)" }, { name = "missed", type = "Bool" }], returns = "Row" },
      { name = "active", args = [{ name = "e", type = "Span" }, { name = "today", type = "Nat" }], returns = "Bool" },
    ],
    helpers = [
      { name = "any_fail",
        lean = m%"
def any_fail (xs : List Tag) : Bool :=
  match xs with
  | [] => false
  | t :: rest => (t == Tag.D) || any_fail rest
"% },
      { name = "all_ok",
        lean = m%"
def all_ok (xs : List Tag) : Bool :=
  xs.all fun t => decide (t == Tag.A)
"% },
      { name = "rank",
        lean = m%"
def rank : Row → Nat
  | .Pass => 0
  | .Unset => 1
  | .Idle => 2
  | .Skip => 3
  | .Gap => 4
  | .Fail => 5
"% },
      { name = "cat",
        lean = m%"
def cat (a b : List Tag) : List Tag := a ++ b
"% },
    ],
    laws = [
      { id = "P1", name = "fail_dominates",
        says = "If any tag in xs is D, the score of xs is Fail.",
        lean = m%"
∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail
"% },
      { id = "P2", name = "pass_needs_all",
        says = "If combine returns Pass, then xs is nonempty, every tag in it is A, and missed is false.",
        lean = m%"
∀ (xs : List Tag) (missed : Bool),
  combine xs missed = Row.Pass →
    xs ≠ [] ∧ all_ok xs = true ∧ missed = false
"% },
      { id = "P3", name = "order_irrelevant",
        says = "With nothing missed, combine gives the same result for a followed by b as for b followed by a.",
        lean = m%"
∀ (a b : List Tag),
  combine (cat a b) false = combine (cat b a) false
"% },
      { id = "P4", name = "more_tags_never_better",
        says = "Putting one more tag in front never lowers the rank of the score, where Pass has rank 0 and Fail rank 5.",
        lean = m%"
∀ (t : Tag) (xs : List Tag),
  rank (score xs) ≤ rank (score (t :: xs))
"% },
      { id = "P5", name = "invalid_span_covers_nothing",
        says = "If a span is active today, it is Valid for some day later than today.",
        lean = m%"
∀ (e : Span) (today : Nat),
  active e today = true → ∃ d, e = Span.Valid d ∧ today < d
"% },
      { id = "P6", name = "other_tags_make_a_gap",
        says = "If no tag in xs is D and not every tag is A, the score of xs is Gap.",
        lean = m%"
∀ (xs : List Tag), any_fail xs = false → all_ok xs = false → score xs = Row.Gap
"% },
      { id = "P7", name = "all_a_scores_pass",
        says = "If every tag in xs is A, the score of xs is Pass.",
        lean = m%"
∀ (xs : List Tag), all_ok xs = true → score xs = Row.Pass
"% },
      { id = "P8", name = "missed_is_fail_or_gap",
        says = "With something missed, combine gives Fail if any tag in xs is D, and Gap otherwise, also for an empty list.",
        lean = m%"
∀ (xs : List Tag), combine xs true = (if any_fail xs = true then Row.Fail else Row.Gap)
"% },
      { id = "P9", name = "nothing_missed_is_the_score",
        says = "With nothing missed, combine of a nonempty list is its score.",
        lean = m%"
∀ (xs : List Tag), xs ≠ [] → combine xs false = score xs
"% },
      { id = "P10", name = "earlier_days_are_active",
        says = "A span valid for day d is active on every day before d.",
        lean = m%"
∀ (d today : Nat), today < d → active (Span.Valid d) today = true
"% },
    ],
    examples = [
      { id = "X1", name = "two_a_tags_pass",
        says = "Two A tags score Pass.",
        lean = m%"
score [Tag.A, Tag.A] = Row.Pass
"% },
      { id = "X2", name = "empty_scores_pass",
        says = "An empty tag list scores Pass.",
        lean = m%"
score [] = Row.Pass
"% },
      { id = "X3", name = "empty_combine_unset",
        says = "Combining an empty tag list with nothing missed gives Unset.",
        lean = m%"
combine [] false = Row.Unset
"% },
      { id = "X4", name = "later_day_is_active",
        says = "A span valid until day 5 is active on day 3.",
        lean = m%"
active (Span.Valid 5) 3 = true
"% },
    ],
    prose_only = [
      { id = "N1",
        says = "A Gap result should be looked at by a person.",
        why = "It is about the reader of the result, not about any function here." },
    ],
    corpus = {
      list_max = 4,
      nat_max = 30,
      cap = 100000,
      out = "conformance/demo_payload.json",
      sha256 = "49c8ba194fc53ad5a6b5b520e0e03463abbb93588d8ff8416afe6d922cb0b630",
      expect_map = { Pass = "pass", Fail = "fail", Gap = "gap", Skip = "skip", Idle = "idle", Unset = "unset" },
      unreached = {
        score = {
          Unset = "An empty list scores Pass, because every tag of an empty list is A; law P4 depends on it.",
          Skip = "No score path produces Skip.",
          Idle = "No score path produces Idle.",
        },
        combine = {
          Skip = "No combine path produces Skip.",
          Idle = "No combine path produces Idle.",
        },
      },
    },
    ties = [
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["score", "combine"],
        test = "tests/demo_payload_conformance.rs" },
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["active"],
        test = "tests/demo_payload_span.rs" },
    ],
  },
}
