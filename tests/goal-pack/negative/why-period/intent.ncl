let change = import "../../change.ncl" in
change.at "prose_only" 0 (std.record.update "why" ".")
  (import "../../payload/intent.ncl")
