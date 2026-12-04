let change = import "../../change.ncl" in
change.corpus "out" "/\u{301}conformance/demo_payload.json"
  (import "../../payload/intent.ncl")
