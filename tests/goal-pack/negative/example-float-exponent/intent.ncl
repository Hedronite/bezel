let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "score [] = Row.Pass ∧ 1e5 = 1e5")
  (import "../../payload/intent.ncl")
