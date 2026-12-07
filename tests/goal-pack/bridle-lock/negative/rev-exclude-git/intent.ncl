{
  product = "fixture",
  slug = "bridle-lock-rg",
  title = "negative reversibility weaken",
  roles = ["writer"],
  review_body = "fixture",
  spec_body = "fixture",
  bridle = {
    seat = "writer",
    reversibility = { exclude_git_dir = false },
  },
  steps = [
    { id = "G0", title = "write", role = "writer", paths = ["src"], pass = "ok", fail = "no" },
  ],
}