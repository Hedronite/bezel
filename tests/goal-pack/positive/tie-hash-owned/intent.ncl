# Neutral lean_spec shape (G4 section 5 translation); domains 781 + 1562 + 992.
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
      { name = "any_fail", args = [{ name = "xs", type = "List(Tag)" }], returns = "Bool",
        lean = m%"
def any_fail (xs : List Tag) : Bool :=
  match xs with
  | [] => false
  | t :: rest => (t == Tag.D) || any_fail rest
"% },
      { name = "all_ok", args = [{ name = "xs", type = "List(Tag)" }], returns = "Bool" },
    ],
    laws = [
      { id = "P1", name = "fail_dominates",
        binders = [{ name = "xs", type = "List(Tag)" }],
        given = ["any_fail(xs) == True"],
        says = "If any tag is D, score(xs) is Fail.",
        lean = m%"
theorem fail_dominates (xs : List Tag) (h : any_fail xs = true) :
    score xs = Row.Fail
"% },
      { id = "P2", name = "pass_needs_all",
        binders = [{ name = "xs", type = "List(Tag)" }, { name = "missed", type = "Bool" }],
        given = ["combine xs missed = Row.Pass"],
        says = "Pass implies nonempty xs, all A, and not missed.",
        lean = m%"
theorem pass_needs_all (xs : List Tag) (missed : Bool)
    (h : combine xs missed = Row.Pass) :
    all_ok xs = true /\ missed = false
"% },
      { id = "P3", name = "order_irrelevant",
        binders = [{ name = "a", type = "List(Tag)" }, { name = "b", type = "List(Tag)" }],
        says = "combine is commutative on cat(a,b) and cat(b,a).",
        lean = m%"
theorem order_irrelevant (a b : List Tag) :
    combine (cat a b) false = combine (cat b a) false
"% },
      { id = "P4", name = "more_tags_never_better",
        binders = [{ name = "t", type = "Tag" }, { name = "xs", type = "List(Tag)" }],
        says = "Adding a tag does not improve score rank.",
        lean = m%"
theorem more_tags_never_better (t : Tag) (xs : List Tag) :
    Nat.le (rank (score (t :: xs))) (rank (score xs)) = true
"% },
      { id = "P5", name = "invalid_span_covers_nothing",
        binders = [{ name = "e", type = "Span" }, { name = "today", type = "Nat" }],
        given = ["active e today = true"],
        exists = [{ name = "d", type = "Nat" }],
        says = "active implies Valid(d) with d > today.",
        lean = m%"
theorem invalid_span_covers_nothing (e : Span) (today : Nat)
    (h : active e today = true) :
    exists d : Nat, e = Span.Valid d /\ Nat.lt today d = true
"% },
    ],
    corpus = {
      list_max = 4,
      nat_max = 30,
      cap = 100000,
      out = "conformance/demo_payload.json",
      expect_map = { Pass = "pass", Fail = "fail", Gap = "gap", Skip = "skip", Idle = "idle", Unset = "unset" },
    },
    ties = [
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["score", "combine"],
        test = "tests/demo_payload_conformance.rs#payload_conformance" },
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["active"],
        test = "tests/demo_payload_span.rs" },
    ],
  },
}