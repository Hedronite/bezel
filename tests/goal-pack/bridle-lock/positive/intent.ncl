{
  product = "fixture",
  slug = "bridle-lock",
  title = "bridle_lock compiler fixture",
  roles = ["writer", "qa"],
  review_body = "fixture",
  spec_body = "fixture",
  pack_forbidden = ["placeholder text in shipped copy"],
  pack_secret_paths = ["secrets/*.token"],
  pack_forbidden_typed = ["merge_red_ci"],
  bridle = { seat = "writer" },
  steps = [
    { id = "G0", title = "owned write paths", role = "writer",
      paths = ["crates/demo/src", "crates/demo/tests"],
      pass = "tests green", fail = "tests red" },
    { id = "G1", title = "qa review", role = "qa", paths = [],
      pass = "review filed", fail = "review missing" },
  ],
}