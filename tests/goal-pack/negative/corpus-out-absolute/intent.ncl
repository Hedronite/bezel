let change = import "../../change.ncl" in
change.corpus "out" "/conformance/demo_payload.json"
  (import "../../payload/intent.ncl")
