{
  product = "fixture",
  slug = "empty",
  title = "empty record",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nEmpty record negative.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["tests/goal-pack/payload/demo_payload.lean", "conformance/demo_payload.json", "tests/demo_payload_conformance.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "tests/goal-pack/payload/demo_payload.lean",
    namespace = "DemoEmpty",
    types = { Tag = ["A"] },
    records = { Row = {} },
    fns = [
      { name = "score", args = [{ name = "n", type = "Nat" }], returns = "Nat" },
    ],
    laws = [
      { id = "E1", name = "stub", binders = [{ name = "n", type = "Nat" }],
        says = "stub", lean = "theorem stub (n : Nat) : score n = n" },
    ],
    corpus = {
      list_max = 0,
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