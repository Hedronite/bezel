let change = import "../../change.ncl" in
change.corpus "out" "conformance/no-owner.json"
  (import "../../payload/intent.ncl")
