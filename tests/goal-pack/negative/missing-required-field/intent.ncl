let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.remove "id")
  (import "../../payload/intent.ncl")
