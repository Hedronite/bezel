let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "name" "score")
  (import "../../payload/intent.ncl")
