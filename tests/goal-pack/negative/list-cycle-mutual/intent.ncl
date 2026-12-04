{
  product = "fixture",
  slug = "cycle",
  title = "list cycle mutual",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nList-cycle mutual negative.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["tests/goal-pack/payload/demo_payload.lean", "conformance/demo_payload.json", "tests/demo_payload_conformance.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "tests/goal-pack/payload/demo_payload.lean",
    namespace = "DemoCycle",
    types = {
      Tag = ["A"],
      Other = { M = { s = "Span" } },
      Span = { Valid = { day = "List(Other)" }, Invalid = {} },
    },
    records = {},
    fns = [
      { name = "score", args = [{ name = "xs", type = "List(Tag)" }], returns = "Tag" },
    ],
    laws = [
      { id = "C1", name = "stub", binders = [{ name = "t", type = "Tag" }],
        says = "stub", lean = "theorem stub (t : Tag) : score [] = t" },
    ],
    corpus = {
      list_max = 2,
      nat_max = 1,
      cap = 100000,
      out = "conformance/demo_payload.json",
      expect_map = {},
    },
    ties = [
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["score"],
        test = "tests/demo_payload_conformance.rs" },
    ],
  },
}