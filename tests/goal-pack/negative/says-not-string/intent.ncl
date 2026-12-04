let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" 5)
  (import "../../payload/intent.ncl")
