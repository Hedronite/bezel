{
  product = "fixture",
  slug = "bridle-lock-uf",
  title = "negative unknown forbidden id",
  roles = ["writer"],
  review_body = "fixture",
  spec_body = "fixture",
  pack_forbidden_typed = ["not_a_real_rule_id"],
  bridle = { seat = "writer" },
  steps = [
    { id = "G0", title = "write", role = "writer", paths = ["src"], pass = "ok", fail = "no" },
  ],
}