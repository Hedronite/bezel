let change = import "../../change.ncl" in
change.corpus "out" "conformance/demo_payload.txt"
  (import "../../payload/intent.ncl")
