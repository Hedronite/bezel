let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "score [] = Row.Pass ∧ (0 : Float32) = 0")
  (import "../../payload/intent.ncl")
