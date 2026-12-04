{
  product = "fixture",
  slug = "record-valid",
  title = "record bool field",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nRecord with a Bool field for render compare.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["spec/record_valid.lean", "conformance/record_valid.json", "tests/record_valid.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "spec/record_valid.lean",
    namespace = "DemoRecord",
    types = { Tag = ["A"] },
    records = { Row = { n = "Bool" } },
    fns = [
      { name = "wrap", args = [{ name = "r", type = "Row" }], returns = "Bool" },
    ],
    laws = [
      { id = "R1", name = "wrap_reads_n", says = "wrap returns the n field of its row.",
        lean = "∀ (r : Row), wrap r = r.n" },
    ],
    examples = [
      { id = "X1", name = "wrap_literal", says = "wrap of a row holding true is true.",
        lean = "wrap { n := true } = true" },
    ],
    corpus = {
      list_max = 0,
      nat_max = 30,
      cap = 100000,
      out = "conformance/record_valid.json",
      expect_map = {},
    },
    ties = [
      { impl = "demo-kit", repo = "Hedronite/demo-kit", fns = ["wrap"],
        test = "tests/record_valid.rs" },
    ],
  },
}
