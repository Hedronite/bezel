let change = import "../../change.ncl" in
change.at "helpers" 0 (std.record.update "returns" "Bool")
  (import "../../payload/intent.ncl")
