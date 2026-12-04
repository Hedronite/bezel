let change = import "../../change.ncl" in
change.at "helpers" 1 (std.record.remove "lean")
  (import "../../payload/intent.ncl")
