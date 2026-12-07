{
  product = "fixture",
  slug = "bridle-lock-ww",
  title = "negative writable path widens owned scope",
  roles = ["writer"],
  review_body = "fixture",
  spec_body = "fixture",
  bridle = { seat = "writer", writable_paths = ["crates"] },
  steps = [
    { id = "G0", title = "owned write paths", role = "writer",
      paths = ["crates/demo/src"],
      pass = "ok", fail = "no" },
  ],
}