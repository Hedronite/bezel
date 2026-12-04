let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "∃ xs, score xs = Row.Pass")
  (import "../../payload/intent.ncl")
