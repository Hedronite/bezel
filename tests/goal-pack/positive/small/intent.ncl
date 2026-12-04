# Small valid lean_spec: the base of the shape negatives and record positives.
{
  product = "fixture",
  slug = "small",
  title = "small lean_spec",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nSmall lean_spec.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["spec/small.lean", "conformance/small.json", "tests/small.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "spec/small.lean",
    namespace = "DemoSmall",
    types = { Tag = ["A"] },
    records = {},
    fns = [ { name = "keep", args = [{ name = "n", type = "Nat" }], returns = "Nat" } ],
    laws = [
      { id = "S1", name = "keep_is_identity", says = "keep returns its argument.",
        lean = "∀ (n : Nat), keep n = n" },
    ],
    examples = [
      { id = "X1", name = "keep_zero", says = "keep 0 is 0.", lean = "keep 0 = 0" },
    ],
    corpus = { list_max = 1, nat_max = 1, cap = 100000, out = "conformance/small.json", expect_map = {} },
    ties = [ { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["keep"], test = "tests/small.rs" } ],
  },
}
