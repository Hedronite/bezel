let change = import "../../change.ncl" in
change.at "fns" 0 (std.record.update "returns" "  ")
  (import "../../payload/intent.ncl")
