let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "exists xs, score xs = Row.Pass")
  (import "../../payload/intent.ncl")
