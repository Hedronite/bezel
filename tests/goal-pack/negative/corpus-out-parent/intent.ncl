let change = import "../../change.ncl" in
change.corpus "out" "../demo_payload.json"
  (import "../../payload/intent.ncl")
