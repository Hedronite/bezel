let change = import "../../change.ncl" in
change.set "repo_path" "spec/elsewhere.lean"
  (import "../../payload/intent.ncl")
