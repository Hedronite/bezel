let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "score [] = Row.Nope")
  (import "../../payload/intent.ncl")
