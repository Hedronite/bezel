{
  product = "fixture",
  slug = "bridle-lock-wo",
  title = "negative writable outside owned paths",
  roles = ["writer"],
  review_body = "fixture",
  spec_body = "fixture",
  bridle = { seat = "writer", writable_paths = ["other/outside"] },
  steps = [
    { id = "G0", title = "write", role = "writer", paths = ["src"], pass = "ok", fail = "no" },
  ],
}